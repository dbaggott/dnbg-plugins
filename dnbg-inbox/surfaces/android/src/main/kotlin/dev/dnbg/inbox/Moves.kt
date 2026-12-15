package dev.dnbg.inbox

import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.changedToDown
import androidx.compose.ui.input.pointer.pointerInput
import kotlin.math.abs
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** How long a card ignores presses after it moved. */
private const val SETTLE_MILLIS = 500L

/**
 * Which items of a list have just moved on screen by something other than
 * scrolling, so that a press meant for one card can't land on the card that
 * took its place.
 */
class Moves {
    /** Tells how far the list scrolled. Goes on the list, as `Modifier.nestedScroll`. */
    val scrolling = object : NestedScrollConnection {
        override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
            scrolled += consumed.y
            return Offset.Zero
        }
    }

    /** How far scrolling has moved the items since the list was first shown. */
    var scrolled = 0f
        private set

    /** The items as last laid out. */
    private var last = Layout(emptySet(), emptyMap(), 0f)

    /** The last move of each item that has not settled since. */
    private val moving = mutableMapOf<Any, Any>()

    fun settling(key: Any) = key in moving

    /** Every item's key, the offsets of the visible ones, and [scrolled] at the time. */
    data class Layout(val keys: Set<Any>, val offsets: Map<Any, Int>, val scrolled: Float)

    /** Records a layout, and returns what ends the move it made, if it made one. */
    fun laidOut(next: Layout): (() -> Unit)? {
        val moved = moved(last, next)
        last = next
        if (moved.isEmpty()) return null
        val move = Any()
        moved.forEach { moving[it] = move }
        return { moving.values.removeAll { it === move } }
    }
}

/** The visible items of [next] that something other than scrolling moved, or that are new, since [last]. */
fun moved(last: Moves.Layout, next: Moves.Layout): Set<Any> {
    val scroll = next.scrolled - last.scrolled
    // Offsets are whole pixels and a scroll is not.
    val moved = next.offsets.filter { (key, offset) -> last.offsets[key]?.let { abs(offset - it - scroll) > 1.5f } == true }.keys
    val appeared = next.offsets.keys - last.offsets.keys
    // Scrolling brings items into view; so does the list closing up.
    val pulled = scroll == 0f || moved.isNotEmpty()
    return moved + appeared.filter { pulled || it !in last.keys }
}

@Composable
fun rememberMoves(list: LazyListState, keys: Set<Any>): Moves {
    val moves = remember { Moves() }
    val current = rememberUpdatedState(keys)
    LaunchedEffect(moves, list) {
        snapshotFlow { Moves.Layout(current.value, list.layoutInfo.visibleItemsInfo.associate { it.key to it.offset }, moves.scrolled) }
            .collect { layout ->
                val settle = moves.laidOut(layout) ?: return@collect
                launch {
                    delay(SETTLE_MILLIS)
                    settle()
                }
            }
    }
    return moves
}

/** Ignores a press that starts while the item [key] is settling. The list still scrolls under it. */
fun Modifier.pressedOnlyStill(moves: Moves, key: Any): Modifier = pointerInput(moves, key) {
    awaitPointerEventScope {
        while (true) {
            val event = awaitPointerEvent(PointerEventPass.Initial)
            if (moves.settling(key)) event.changes.filter { it.changedToDown() }.forEach { it.consume() }
        }
    }
}
