package com.ghostthread.ghost_thread.wear

import androidx.concurrent.futures.CallbackToFutureAdapter
import androidx.wear.protolayout.ActionBuilders
import androidx.wear.protolayout.LayoutElementBuilders
import androidx.wear.protolayout.ModifiersBuilders
import androidx.wear.protolayout.ResourceBuilders
import androidx.wear.protolayout.TimelineBuilders
import androidx.wear.tiles.RequestBuilders
import androidx.wear.tiles.TileBuilders
import androidx.wear.tiles.TileService
import com.google.common.util.concurrent.ListenableFuture

class CaptureTile : TileService() {
    override fun onTileRequest(request: RequestBuilders.TileRequest): ListenableFuture<TileBuilders.Tile> {
        val launch = ActionBuilders.LaunchAction.Builder().setAndroidActivity(
            ActionBuilders.AndroidActivity.Builder().setPackageName(packageName)
                .setClassName(WearCaptureActivity::class.java.name).build(),
        ).build()
        val click = ModifiersBuilders.Clickable.Builder().setId("capture").setOnClick(launch).build()
        val label = LayoutElementBuilders.Text.Builder().setText("Capture thought")
            .setModifiers(ModifiersBuilders.Modifiers.Builder().setClickable(click).build()).build()
        val layout = LayoutElementBuilders.Layout.Builder().setRoot(label).build()
        val entry = TimelineBuilders.TimelineEntry.Builder().setLayout(layout).build()
        return completed(TileBuilders.Tile.Builder().setResourcesVersion("1")
            .setTileTimeline(TimelineBuilders.Timeline.Builder().addTimelineEntry(entry).build()).build())
    }

    override fun onTileResourcesRequest(request: RequestBuilders.ResourcesRequest): ListenableFuture<ResourceBuilders.Resources> =
        completed(ResourceBuilders.Resources.Builder().setVersion("1").build())

    private fun <T> completed(value: T): ListenableFuture<T> =
        CallbackToFutureAdapter.getFuture { completer ->
            completer.set(value)
            "GhostThread capture tile"
        }
}
