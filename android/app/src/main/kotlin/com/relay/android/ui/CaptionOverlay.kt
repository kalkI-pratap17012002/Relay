package com.relay.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * Bottom-anchored caption overlay, meant to be stacked on top of [CastReceiverScreen]'s
 * `AndroidView`-wrapped `SurfaceViewRenderer` inside a `Box`. Renders nothing when there is no
 * active cue text.
 */
@Composable
fun CaptionOverlay(
    currentCueText: String?,
    modifier: Modifier = Modifier,
    fontSizeSp: Int = 18
) {
    if (currentCueText.isNullOrBlank()) return
    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(bottom = 32.dp, start = 16.dp, end = 16.dp),
        contentAlignment = Alignment.BottomCenter
    ) {
        Text(
            text = currentCueText,
            color = Color.White,
            fontSize = fontSizeSp.sp,
            textAlign = TextAlign.Center,
            modifier = Modifier
                .background(Color.Black.copy(alpha = 0.6f))
                .padding(horizontal = 12.dp, vertical = 6.dp)
        )
    }
}
