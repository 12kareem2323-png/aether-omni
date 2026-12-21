package io.github.kareem2323.aetheromni

import android.app.PendingIntent
import android.app.role.RoleManager
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.RemoteViews
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.StartActivityForResult
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.EditNote
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp

/** Static buttons only. No timer, notebook data, receiver exports or mutable intents. */
class CaptureWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        if (ids.isNotEmpty()) manager.updateAppWidget(ids, layout(context))
    }

    companion object {
        const val NOTE = "io.github.kareem2323.aetheromni.NEW_NOTE"
        const val TASK = "io.github.kareem2323.aetheromni.NEW_TASK"
        const val DRAW = "io.github.kareem2323.aetheromni.DRAW"
        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, CaptureWidget::class.java))
            if (ids.isNotEmpty()) manager.updateAppWidget(ids, layout(context))
        }

        internal fun layout(ctx: Context, light: Boolean = ctx.getSharedPreferences("aether", 0).getBoolean("sticker", false)): RemoteViews {
            val card = RemoteViews(ctx.packageName, R.layout.quick_widget)
            fun launch(button: Int, intent: Intent) {
                val pending = PendingIntent.getActivity(ctx, button, intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                card.setOnClickPendingIntent(button, pending)
            }
            launch(R.id.widget_open, Intent(ctx, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
            })
            card.setInt(R.id.widget_body, "setBackgroundResource",
                if (light) R.drawable.widget_paper else R.drawable.widget_onyx)
            for ((id, action) in listOf(R.id.widget_note to NOTE, R.id.widget_task to TASK, R.id.widget_sketch to DRAW)) {
                launch(id, Intent(ctx,JotActivity::class.java).setAction(action))
                if (light) {
                    card.setTextColor(when (id) {
                        R.id.widget_note -> R.id.note_label
                        R.id.widget_task -> R.id.task_label
                        else -> R.id.sketch_label
                    }, 0xff171721.toInt())
                    when (id) {
                        R.id.widget_note -> card.setImageViewResource(R.id.note_glyph, R.drawable.widget_note_ink)
                        R.id.widget_task -> card.setImageViewResource(R.id.task_glyph, R.drawable.widget_task_ink)
                        else -> card.setImageViewResource(R.id.sketch_glyph, R.drawable.widget_sketch_ink)
                    }
                    card.setInt(id, "setBackgroundResource", if (id == R.id.widget_task)
                        R.drawable.widget_lilac else R.drawable.widget_white)
                }
            }
            return card
        }
    }
}

/** Only a user tapping the button can initiate the system's default app prompt. */
@Composable
fun NotesRoleSetting() {
    if (Build.VERSION.SDK_INT < 34) return
    val context = LocalContext.current
    val roles = context.getSystemService(RoleManager::class.java) ?: return
    if (!roles.isRoleAvailable(RoleManager.ROLE_NOTES)) return
    var active by remember { mutableStateOf(roles.isRoleHeld(RoleManager.ROLE_NOTES)) }
    val choose = rememberLauncherForActivityResult(StartActivityForResult()) {
        active = roles.isRoleHeld(RoleManager.ROLE_NOTES)
    }
    Spacer(Modifier.height(20.dp))
    SectionTitle("System note shortcut")
    Hint("Start a blank page with Android’s note shortcut on supported devices. Unlock before writing.")
    Spacer(Modifier.height(8.dp))
    if (active) Hint("Aether is the default notes app. You can change it in Android settings.")
    else Pill("Choose default notes app", Icons.Rounded.EditNote) {
        choose.launch(roles.createRequestRoleIntent(RoleManager.ROLE_NOTES))
    }
}
