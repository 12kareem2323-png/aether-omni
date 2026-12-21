package io.github.kareem2323.aetheromni

import android.os.Bundle
import android.content.Intent
import androidx.activity.viewModels
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.compose.animation.*
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.unit.*
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.window.layout.*
import io.github.kareem2323.aetheromni.core.*

class MainActivity : ComponentActivity() {
    private val model by viewModels<NotebookModel>()

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        model.receive(intent)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (savedInstanceState == null) model.receive(intent)
        val layout = WindowInfoTracker.getOrCreate(this).windowLayoutInfo(this)
        setContent {
            val info by layout.collectAsStateWithLifecycle(initialValue = null)
            val hinge = info?.displayFeatures?.filterIsInstance<FoldingFeature>()?.firstOrNull {
                it.isSeparating || it.orientation == FoldingFeature.Orientation.VERTICAL
            }
            AetherTheme(model.sticker, model.motion) { NotebookWindow(model, hinge) }
        }
    }
}

class Documents(val open: () -> Unit, val markdown: (Note) -> Unit, val archive: (Note?) -> Unit, val subject: (String) -> Unit)

@Composable
private fun documentActions(model: NotebookModel): Documents {
    val open = rememberLauncherForActivityResult(OpenDocument()) { it?.let(model::readFile) }
    val plain = rememberLauncherForActivityResult(CreateDocument("text/markdown")) {
        if (it != null) model.export(it, false)
    }
    val archive = rememberLauncherForActivityResult(CreateDocument("application/zip")) {
        if (it != null) model.export(it, true)
    }
    return Documents(
        { open.launch(arrayOf("*/*")) },
        { note ->
            model.exporting(note.id)
            plain.launch(Packages.filename(note) + ".md")
        },
        { note ->
            model.exporting(note?.id ?: "*")
            archive.launch((note?.let(Packages::filename) ?: "Aether notebook") + ".zip")
        },
        { folder ->
            model.exporting("folder:$folder")
            archive.launch("Aether - " + folder.substringAfterLast('/').ifBlank { "Unfiled" } + ".zip")
        }
    )
}

@Composable
private fun NotebookWindow(model: NotebookModel, hinge: FoldingFeature?) {
    val state by model.library.state.collectAsStateWithLifecycle()
    val files = documentActions(model)
    val snack = remember { SnackbarHostState() }
    val p = palette
    val insets = WindowInsets.systemBars.union(WindowInsets.displayCutout)
    BackHandler(model.screen != Page.Library || model.tray != Tray.None) { model.back() }
    BackHandler(model.screen == Page.Library && (model.query.isNotBlank() || model.filter != Filter.Notes)) {
        if (model.query.isNotBlank()) model.query = "" else model.filter = Filter.Notes
    }
    LaunchedEffect(model) { model.notices.collect { snack.showSnackbar(it) } }
    Box(Modifier.fillMaxSize().background(p.canvas).windowInsetsPadding(insets)) {
        if (!state.ready) {
            if (state.unreadable < 0) Pill("Retry opening notes", null, modifier = Modifier.align(Alignment.Center)) { model.library.retry() }
            else CircularProgressIndicator(Modifier.align(Alignment.Center), color = p.accent)
            return@Box
        }
        LaunchedEffect(state.ready, model.currentId) {
            if (model.currentId.isNotEmpty() && state.get(model.currentId) == null) model.home()
        }
        Column(Modifier.fillMaxSize()) {
            if (state.failures.isNotEmpty()) {
                Row(Modifier.fillMaxWidth().background(p.control).padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Text("Changes aren’t saved. Keep Aether open.", Modifier.weight(1f), color = p.danger)
                    TextButton(onClick = model.library::retry) { Text("Retry", color = p.accent) }
                }
            }
            if (model.loading) LinearProgressIndicator(Modifier.fillMaxWidth(), color = p.accent)
            BoxWithConstraints(Modifier.fillMaxSize()) {
                val d = LocalDensity.current
                val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
                val bounds = hinge?.bounds
                val vertical = hinge?.orientation == FoldingFeature.Orientation.VERTICAL
                val split = with(d) {
                    if (bounds == null) 0.dp
                    else if (vertical) (bounds.left - insets.getLeft(d, LayoutDirection.Ltr)).toDp()
                    else (bounds.top - insets.getTop(d)).toDp()
                }
                val gap = with(d) { (if (vertical) bounds?.width() else bounds?.height())?.toDp()?.coerceAtLeast(1.dp) ?: 1.dp }
                val book = vertical && split >= 230.dp && maxWidth - split - gap >= 230.dp
                val tabletop = !vertical && split >= 170.dp && maxHeight - split - gap >= 170.dp
                val wide = maxWidth >= 600.dp && maxHeight >= 420.dp &&
                    model.screen !in listOf(Page.Scan, Page.Draw)
                val dual = !tabletop && (book || wide)
                val libraryWidth = when {
                    book && rtl -> maxWidth - split - gap
                    book -> split
                    else -> (maxWidth * .35f).coerceIn(285.dp, 400.dp)
                }
                val library: @Composable () -> Unit = { LibraryScreen(model, state, files, dual) }
                val detail: @Composable () -> Unit = {
                    val motion = moving
                    val key = model.screen to model.currentId
                    AnimatedContent(key, transitionSpec = {
                        if (motion) {
                            val direction = if (targetState.first == Page.Library) -1 else 1
                            (fadeIn(tween(170)) + slideInHorizontally(tween(190)) { direction * it / 22 })
                                .togetherWith(fadeOut(tween(90))).using(null)
                        } else EnterTransition.None togetherWith ExitTransition.None
                    }, label = "Notebook") { (page, id) ->
                        val note = state.get(id)
                        when (page) {
                            Page.Library -> if (dual) BeamLab(model, welcome = true) else library()
                            Page.Lab -> BeamLab(model)
                            Page.Note -> if (note != null) Editor(model, state, note, files, dual)
                            Page.Draw -> if (note != null) BoardEditor(model, note)
                            Page.Scan -> ScanScreen(model)
                        }
                    }
                }
                when {
                    tabletop -> {
                        // The IME occupies the bottom of the *window*, not the bottom
                        // of each pane. Never subtract the entire keyboard twice.
                        val ime = with(d) { (WindowInsets.ime.getBottom(d) - insets.getBottom(d)).coerceAtLeast(0).toDp() }
                        val height = (maxHeight - ime).coerceIn(1.dp, split)
                        Column(Modifier.consumeWindowInsets(WindowInsets.ime)) {
                            Box(Modifier.fillMaxWidth().height(height)) { detail() }
                            Spacer(Modifier.fillMaxWidth().height(split - height + gap).background(p.edge))
                            Box(Modifier.weight(1f).fillMaxWidth()) {
                                if (ime == 0.dp) TabletopTools(model, state)
                            }
                        }
                    }
                    dual -> Row {
                        Box(Modifier.width(libraryWidth)) { library() }
                        Spacer(Modifier.fillMaxHeight().width(gap).background(p.edge))
                        Box(Modifier.weight(1f).fillMaxHeight()) { detail() }
                    }
                    else -> detail()
                }
            }
        }
        SnackbarHost(snack, Modifier.align(Alignment.BottomCenter).imePadding().padding(bottom = 60.dp))
        val incoming = model.incoming
        if (incoming == null) Dialogs(model, state) else ReviewShare(model, incoming)
    }
}
