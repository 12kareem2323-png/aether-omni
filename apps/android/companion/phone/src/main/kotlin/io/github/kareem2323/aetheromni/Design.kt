package io.github.kareem2323.aetheromni

import androidx.activity.compose.LocalActivity
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import androidx.core.view.WindowCompat

@Immutable
data class Colours(
    val canvas: Color, val card: Color, val control: Color, val text: Color,
    val dim: Color, val accent: Color, val action: Color, val highlight: Color, val danger: Color,
    val sticker: Boolean
) {
    val corner get() = RoundedCornerShape(if (sticker) 24.dp else 19.dp)
    val edge get() = if (sticker) Color.Black else text.copy(alpha = .105f)
}

val blueHour = Colours(
    Color(0xff171721), Color(0xff20202d), Color(0xff2a2a39), Color(0xffededf3),
    Color(0xffb4b5c7), Color(0xffaebcff), Color(0xff485bd6), Color(0xff313858), Color(0xffffb6b6), false
)
val stickerBook = Colours(
    Color(0xffdceeff), Color.White, Color(0xfff2f7ff), Color(0xff121217),
    Color(0xff414859), Color(0xff392c9c), Color(0xff101014), Color(0xffe9ccff), Color(0xff972d14), true
)
val LocalColours = staticCompositionLocalOf { blueHour }
val LocalMotion = staticCompositionLocalOf { true }
val palette: Colours @Composable get() = LocalColours.current
val moving: Boolean @Composable get() = LocalMotion.current

@Composable
fun AetherTheme(sticker: Boolean, animate: Boolean, content: @Composable () -> Unit) {
    val p = if (sticker) stickerBook else blueHour
    val scheme = (if (sticker) lightColorScheme() else darkColorScheme()).copy(
        primary = p.action, onPrimary = Color.White, surface = p.card, background = p.canvas,
        onBackground = p.text, onSurface = p.text, onSurfaceVariant = p.dim, surfaceContainer = p.card,
        surfaceContainerHigh = p.control, secondaryContainer = p.highlight, onSecondaryContainer = p.text,
        error = p.danger, outline = p.edge
    )
    val window = LocalActivity.current?.window
    SideEffect {
        if (window != null) WindowCompat.getInsetsController(window, window.decorView).apply {
            isAppearanceLightStatusBars = sticker
            isAppearanceLightNavigationBars = sticker
        }
    }
    CompositionLocalProvider(LocalColours provides p, LocalMotion provides (animate && android.animation.ValueAnimator.areAnimatorsEnabled())) {
        MaterialTheme(colorScheme = scheme) { content() }
    }
}

fun Modifier.surface(p: Colours, fill: Color = p.card, shape: Shape = p.corner, outlined: Boolean = false): Modifier =
    clip(shape).background(fill).then(if (p.sticker || outlined) Modifier.border(1.dp, p.edge, shape) else Modifier)

@Composable
fun Glyph(icon: ImageVector, name: String, modifier: Modifier = Modifier, active: Boolean = false,
          enabled: Boolean = true, tint: Color = palette.text, onClick: () -> Unit) {
    val p = palette
    IconButton(onClick, modifier.size(48.dp), enabled = enabled) {
        Box(Modifier.size(37.dp).clip(CircleShape).background(if (active) p.highlight else Color.Transparent),
            contentAlignment = Alignment.Center) {
            Icon(icon, name, Modifier.size(22.dp), tint = if (enabled) tint else tint.copy(alpha = .36f))
        }
    }
}

@Composable
fun Pill(text: String, icon: ImageVector?, modifier: Modifier = Modifier, primary: Boolean = false,
         fill: Color? = null, enabled: Boolean = true, onClick: () -> Unit) {
    val p = palette
    val color = if (primary) Color.White else p.text
    Row(
        modifier.heightIn(min = 48.dp)
            .surface(p, fill ?: if (primary) p.action else p.control, CircleShape)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally)
    ) {
        if (icon != null) Icon(icon, null, Modifier.size(19.dp), tint = color)
        Text(text, color = if (enabled) color else color.copy(alpha = .52f),
            fontWeight = if (p.sticker) FontWeight.Bold else FontWeight.Medium,
            fontSize = 15.sp, lineHeight = 19.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier) {
    Text(text, modifier, color = palette.text, fontWeight = FontWeight.SemiBold, fontSize = 18.sp, lineHeight = 24.sp)
}

@Composable
fun Hint(text: String, modifier: Modifier = Modifier, lines: Int = Int.MAX_VALUE) {
    Text(text, modifier, color = palette.dim, fontSize = 14.sp, lineHeight = 20.sp, maxLines = lines, overflow = TextOverflow.Ellipsis)
}

@Composable
fun Option(text: String, icon: ImageVector, onClick: () -> Unit) {
    DropdownMenuItem(text = { Text(text) }, onClick = onClick,
        leadingIcon = { Icon(icon, null, Modifier.size(21.dp), tint = palette.text) })
}
