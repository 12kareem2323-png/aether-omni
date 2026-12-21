package io.github.kareem2323.aetheromni.wear

import android.app.Application
import android.app.RemoteInput
import android.content.ActivityNotFoundException
import android.os.Bundle
import android.speech.RecognizerIntent
import androidx.activity.ComponentActivity
import androidx.activity.viewModels
import androidx.activity.compose.*
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import androidx.compose.animation.*
import androidx.compose.animation.core.tween
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.*
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Notes
import androidx.core.content.edit
import androidx.compose.material.icons.rounded.*
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.wear.compose.foundation.lazy.*
import androidx.wear.compose.material3.*
import androidx.wear.input.RemoteInputIntentHelper
import io.github.kareem2323.aetheromni.core.*
import kotlinx.coroutines.launch

private val Ink = Color(0xffededf3)
private val Muted = Color(0xffc3c3cc)
private val Panel = Color(0xff222232)
private val Blue = Color(0xffaabaff)

private enum class Screen { Home, Compose, Edit, Entry, History, Bin, Code, Settings, Privacy }

class WatchModel(app: Application) : AndroidViewModel(app) {
    val library = (app as WatchApp).library
    var tileAction by mutableStateOf<String?>(null)
}

class WatchApp : Application() {
    val library by lazy { Library(noBackupFilesDir.resolve("Wrist")) }
}

class MainActivity : ComponentActivity() {
    private val model by viewModels<WatchModel>()

    private fun capture(intent: android.content.Intent) {
        val requested = runCatching { intent.getStringExtra(CAPTURE_ACTION) }.getOrNull()
        if (requested == "note" || requested == "task") model.tileAction = requested
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        capture(intent)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) capture(intent)
        setContent { MaterialTheme { Wrist(model) } }
    }
}

@Composable
private fun Wrist(model: WatchModel = viewModel()) {
    val ctx = LocalContext.current
    val prefs = remember { ctx.getSharedPreferences("wear", 0) }
    var motion by remember { mutableStateOf(prefs.getBoolean("motion", true)) }
    var screen by rememberSaveable { mutableStateOf(Screen.Home) }
    var id by rememberSaveable { mutableStateOf("") }
    var task by rememberSaveable { mutableStateOf(false) }
    var draft by rememberSaveable { mutableStateOf("") }
    var message by rememberSaveable { mutableStateOf("") }
    var fromHistory by rememberSaveable { mutableStateOf(false) }
    var justSaved by rememberSaveable { mutableStateOf(false) }
    var saving by remember { mutableStateOf(false) }
    val library = model.library
    val state by library.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val haptic = LocalHapticFeedback.current
    val saved = state.get(id)

    fun setDraft(value: String?) {
        if (value.isNullOrBlank()) return
        draft = value.trim().replace(Regex("[\\p{Cc}]+"), " ")
        message = ""
        screen = Screen.Compose
    }
    val input = rememberLauncherForActivityResult(StartActivityForResult()) { result ->
        setDraft(result.data?.let { RemoteInput.getResultsFromIntent(it)?.getCharSequence("note")?.toString() })
    }
    val speech = rememberLauncherForActivityResult(StartActivityForResult()) { result ->
        val recognised = result.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
        if (recognised.isNullOrBlank()) message = "No words received. Try typing."
        setDraft(recognised)
    }

    fun requestInput() {
        val intent = RemoteInputIntentHelper.createActionRemoteInputIntent()
        val title = if (task) "Add task" else "Take a note"
        RemoteInputIntentHelper.putTitleExtra(intent, title)
        RemoteInputIntentHelper.putRemoteInputsExtra(intent, listOf(RemoteInput.Builder("note").setLabel(title).build()))
        try { input.launch(intent) } catch (_: ActivityNotFoundException) { screen = Screen.Edit }
    }
    fun start(asTask: Boolean) {
        fromHistory = false
        task = asTask
        message = ""
        draft = ""
        screen = Screen.Compose
        requestInput()
    }
    fun open(note: Note) {
        fromHistory = screen == Screen.History
        id = note.id
        justSaved = false
        screen = Screen.Entry
    }
    fun back() {
        screen = when (screen) {
            Screen.Code -> Screen.Entry
            Screen.Edit -> Screen.Compose
            Screen.Entry -> when {
                saved?.removed == true -> Screen.Bin
                fromHistory -> Screen.History
                else -> Screen.Home
            }
            Screen.Bin -> Screen.History
            Screen.Privacy -> Screen.Settings
            else -> Screen.Home
        }
    }
    BackHandler(screen != Screen.Home, onBack = ::back)
    Box(Modifier.fillMaxSize().background(Color.Black), contentAlignment = Alignment.Center) {
        if (!state.ready) {
            if (state.unreadable < 0) Action("Retry", Icons.Rounded.Refresh) { library.retry() }
            else Text("Opening…", color = Muted)
            return@Box
        }
        LaunchedEffect(model.tileAction) {
            val action = model.tileAction ?: return@LaunchedEffect
            model.tileAction = null
            // Don't discard a draft or interrupt system text input when the tile is tapped twice.
            if (screen != Screen.Compose && screen != Screen.Edit) start(action == "task")
        }
        LaunchedEffect(screen, saved == null) {
            if (saved == null && screen in listOf(Screen.Entry, Screen.Code)) screen = Screen.Home
        }
        // Let Android's duration scale apply, including a system-wide animation scale of zero.
        AnimatedContent(screen, transitionSpec = {
            if (motion && android.animation.ValueAnimator.areAnimatorsEnabled()) fadeIn(tween(120)) togetherWith fadeOut(tween(85))
            else EnterTransition.None togetherWith ExitTransition.None
        }, label = "Watch page") { page ->
            when (page) {
                Screen.Home -> {
                    val recent = state.notes.filterNot { it.removed }
                    WatchList {
                        item { Brand() }
                        item { Action("Take a note", Icons.Rounded.EditNote, primary = true) { start(false) } }
                        item { Action("Add task", Icons.Rounded.AddTask) { start(true) } }
                        if (state.unreadable > 0) item { Caption("Some notes couldn’t open") }
                        if (state.failures.isNotEmpty()) item {
                            Action("Retry save", Icons.Rounded.SyncProblem) { library.retry() }
                        }
                        if (recent.isNotEmpty()) item { Caption("Recent") }
                        items(recent.take(4), key = { it.id }) { n -> EntryRow(n) { open(n) } }
                        item { Action("History", Icons.Rounded.History) { screen = Screen.History } }
                        item { Action("Settings", Icons.Rounded.Settings) { screen = Screen.Settings } }
                    }
                }
                Screen.Settings -> WatchList {
                    item { Caption("Settings") }
                    item {
                        Action(if (motion) "Motion on" else "Motion off", Icons.Rounded.Animation) {
                            motion = !motion
                            prefs.edit { putBoolean("motion", motion) }
                        }
                    }
                    item { Action("Privacy policy", Icons.Rounded.PrivacyTip) { screen = Screen.Privacy } }
                    item { Caption("Notes stay on this watch until you share a copy.") }
                    item { Action("Done", Icons.Rounded.Check) { back() } }
                }
                Screen.Privacy -> WatchList {
                    item { Caption("Privacy policy") }
                    item { BodyText("Aether Omni for Wear OS") }
                    item { Caption("21 December 2026") }
                    item { BodyText("Notes, tasks and settings stay in private app storage on this watch. Aether has no internet permission, account, ads or analytics.") }
                    item { BodyText("Your keyboard or voice provider may process input online. Aether receives the text and doesn’t record audio.") }
                    item { BodyText("Anyone who scans your QR code can read the text. A phone copy is separate.") }
                    item { BodyText("Deleted entries can be restored. Clear app storage or uninstall to erase all watch entries. Remove phone copies separately.") }
                    item { Caption("Privacy contact") }
                    item { BodyText("12kareem2323@gmail.com") }
                    item { BodyText("We use your email to reply. Leave out personal notes and codes.") }
                    item { Action("Done", Icons.Rounded.Check) { back() } }
                }
                Screen.History, Screen.Bin -> {
                    val bin = page == Screen.Bin
                    val visible = state.notes.filter { it.removed == bin }
                    WatchList {
                        item { Caption(if (bin) "Deleted" else "On this watch") }
                        if (visible.isEmpty()) item { Caption(if (bin) "Nothing deleted" else "No entries yet") }
                        items(visible, key = { it.id }) { n -> EntryRow(n) { open(n) } }
                        if (!bin) item { Action("Deleted", Icons.Rounded.DeleteOutline) { screen = Screen.Bin } }
                        item { Action("Back", Icons.Rounded.Close) { back() } }
                    }
                }
                Screen.Compose -> WatchList {
                    item { Caption(if (task) "New task" else "New note") }
                    if (draft.isNotEmpty()) item { BodyText(draft) }
                    if (draft.isNotBlank() && draft.length <= 500) item {
                        Action(if (saving) "Saving…" else "Save", Icons.Rounded.Check, primary = true) {
                            if (!saving && draft.isNotBlank()) {
                                saving = true
                                val kind = if (task) WristEntry.Kind.TASK else WristEntry.Kind.NOTE
                                val entry = WristEntry(newId(), kind, draft.trim())
                                library.save(entry.asNote().copy(id = entry.id, receipt = null))
                                scope.launch {
                                    library.committed(entry.id)
                                    saving = false
                                    if (screen == Screen.Compose) {
                                        id = entry.id
                                        draft = ""
                                        justSaved = true
                                        screen = Screen.Entry
                                        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    }
                                }
                            }
                        }
                    }
                    if (draft.length > 500) item { Caption("Shorten to 500 characters") }
                    if (message.isNotBlank()) item { Caption(message) }
                    item { Action(if (draft.isEmpty()) "Type" else "Edit", Icons.Rounded.Keyboard) { screen = Screen.Edit } }
                    item {
                        Action("Speak", Icons.Rounded.Mic) {
                            val intent = android.content.Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                                .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                            try { speech.launch(intent) }
                            catch (_: ActivityNotFoundException) { message = "Dictation unavailable. Try typing." }
                        }
                    }
                    item { Action("Cancel", Icons.Rounded.Close) { back() } }
                }
                Screen.Edit -> Keyboard(draft, { draft = it.replace(Regex("[\\p{Cc}]+"), " ") }, { setDraft(draft); screen = Screen.Compose })
                Screen.Entry -> if (saved != null) {
                    val entry = remember(saved.raw) { WristEntry.from(saved) }
                    val failed = saved.id in state.failures
                    val pending = saved.id in state.pending
                    WatchList {
                        item {
                            Caption(when {
                                failed -> "Not saved"
                                pending -> "Saving…"
                                saved.removed -> "Deleted"
                                justSaved -> "Saved on watch"
                                entry.kind == WristEntry.Kind.NOTE -> "Note"
                                entry.kind == WristEntry.Kind.DONE -> "Completed"
                                else -> "Task"
                            })
                        }
                        item { BodyText(entry.text) }
                        if (failed) item { Action("Retry", Icons.Rounded.Refresh) { library.retry() } }
                        if (saved.removed) item { Action("Restore", Icons.Rounded.Restore, primary = true) {
                            library.edit(saved.id) { it.copy(removed = false) }
                            screen = Screen.Home
                        } }
                        else {
                            if (entry.kind != WristEntry.Kind.NOTE) item {
                                val done = entry.kind == WristEntry.Kind.DONE
                                Action(if (done) "Reopen" else "Complete", Icons.Rounded.CheckCircleOutline, primary = true) {
                                    justSaved = false
                                    library.edit(saved.id) { WristEntry.from(it).toggleOnWatch(it) }
                                }
                            }
                            item { Action("Show QR", Icons.Rounded.QrCode2, primary = entry.kind == WristEntry.Kind.NOTE) {
                                screen = Screen.Code
                            } }
                            item { Action("Home", Icons.Rounded.Home) { screen = Screen.Home } }
                            item { Action("Delete", Icons.Rounded.DeleteOutline) {
                                library.edit(saved.id) { it.copy(removed = true) }
                                justSaved = false
                            } }
                        }
                    }
                }
                Screen.Code -> saved?.let { CodeScreen(it, ::back) }
            }
        }
    }
}

@Composable
private fun WatchList(content: ScalingLazyListScope.() -> Unit) {
    val state = rememberScalingLazyListState(initialCenterItemIndex = 0)
    ScalingLazyColumn(
        state = state, modifier = Modifier.fillMaxSize(), autoCentering = null,
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 23.dp),
        verticalArrangement = Arrangement.spacedBy(5.dp), content = content
    )
}

@Composable
private fun Brand() {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Image(painterResource(R.drawable.aether), null, Modifier.size(23.dp))
        Text("Aether", color = Ink, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun Caption(text: String) {
    Text(text, Modifier.fillMaxWidth(.86f).padding(vertical = 4.dp), color = Muted, fontSize = 13.sp,
        lineHeight = 16.sp, textAlign = TextAlign.Center, maxLines = 5)
}

@Composable
private fun BodyText(text: String) {
    Text(text, Modifier.fillMaxWidth(.89f).padding(vertical = 4.dp), color = Ink, fontSize = 16.sp,
        lineHeight = 19.sp, textAlign = TextAlign.Center)
}

@Composable
private fun Action(title: String, icon: ImageVector, primary: Boolean = false, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clip(CircleShape).background(if (primary) Blue else Panel)
            .clickable(role = Role.Button, onClick = onClick).heightIn(min = 48.dp)
            .padding(horizontal = 10.dp, vertical = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(icon, null, tint = if (primary) Color.Black else Blue, modifier = Modifier.size(22.dp))
        Text(title, color = if (primary) Color.Black else Ink, maxLines = 2, overflow = TextOverflow.Ellipsis,
            fontSize = 14.sp, lineHeight = 16.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun EntryRow(note: Note, onClick: () -> Unit) {
    val entry = remember(note.raw) { WristEntry.from(note) }
    val icon = when (entry.kind) {
        WristEntry.Kind.NOTE -> Icons.AutoMirrored.Rounded.Notes
        WristEntry.Kind.TASK -> Icons.Rounded.RadioButtonUnchecked
        WristEntry.Kind.DONE -> Icons.Rounded.TaskAlt
    }
    Action(entry.text, icon, onClick = onClick)
}

@Composable
private fun Keyboard(draft: String, onChange: (String) -> Unit, done: () -> Unit) {
    val focus = remember { FocusRequester() }
    Column(Modifier.fillMaxSize().padding(horizontal = 28.dp, vertical = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        BasicTextField(draft, { onChange(it.replace('\n',' ')) }, Modifier.fillMaxWidth().focusRequester(focus)
            .background(Panel, RoundedCornerShape(16.dp)).padding(10.dp),
            textStyle = TextStyle(color = Ink, fontSize = 16.sp), cursorBrush = SolidColor(Blue), maxLines = 3,
            keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(imeAction = androidx.compose.ui.text.input.ImeAction.Done),
            keyboardActions = androidx.compose.foundation.text.KeyboardActions(onDone = { done() }))
        Spacer(Modifier.height(6.dp))
        Action("Review", Icons.Rounded.Check, primary = true, onClick = done)
    }
    LaunchedEffect(Unit) { focus.requestFocus() }
}
