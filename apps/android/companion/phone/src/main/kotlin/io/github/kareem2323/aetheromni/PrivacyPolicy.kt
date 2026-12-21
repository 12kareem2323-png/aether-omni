package io.github.kareem2323.aetheromni

import android.content.ActivityNotFoundException
import android.content.Intent
import android.widget.Toast
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri

private const val policy = "https://12kareem2323-png.github.io/aether-omni/android-privacy.html"

// The policy remains readable offline, including on devices with no browser.
@Composable
internal fun PrivacyPolicy() {
    val context = LocalContext.current
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(top = 8.dp, bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Hint("Aether Omni for Android · 21 December 2026")
        SectionTitle("Your notebook")
        Hint("Aether stores notes, drawings, tasks, settings and watch transfer records in this app’s private storage. It has no account, internet permission, advertising or analytics. We don’t receive your notebook or sell your data.")
        if (hasTopics) {
            SectionTitle("Related ideas")
            Hint("When you ask for a comparison, Aether processes excerpts on this device. Put private: true or ai: off in a page’s YAML header to skip it. It can still appear in normal search and exports.")
        }
        SectionTitle("Camera and transfers")
        Hint("The optional camera reads watch codes while you scan. You can choose a QR image instead. Aether processes the image here and doesn’t save it. A QR code contains readable text. Review the copy before saving it.")
        Hint("Aether reads files and shared text you choose. Exports go to the destination you pick. Your keyboard, file provider and browser may use online services under their own privacy policies.")
        SectionTitle("Deleting your data")
        Hint("Deleted notes stay in Deleted so you can restore them. To erase the whole notebook and its settings, clear Aether’s storage in Android Settings or uninstall the app. Export anything you want to keep first. Remove external copies and watch entries separately.")
        SectionTitle("Contact")
        SelectionContainer { Hint("12kareem2323@gmail.com") }
        Hint("If you email us, we use what you send to answer your request. Leave out private notes and QR codes.")
        Pill("Open policy in browser", Icons.AutoMirrored.Rounded.OpenInNew, Modifier.fillMaxWidth()) {
            try {
                context.startActivity(Intent(Intent.ACTION_VIEW, policy.toUri()))
            } catch (_: ActivityNotFoundException) {
                Toast.makeText(context, "No web browser available.", Toast.LENGTH_SHORT).show()
            } catch (_: SecurityException) {
                Toast.makeText(context, "This device blocked the browser.", Toast.LENGTH_SHORT).show()
            }
        }
    }
}
