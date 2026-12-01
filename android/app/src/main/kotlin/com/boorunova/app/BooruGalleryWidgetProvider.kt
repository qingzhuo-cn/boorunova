package com.boorunova.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import java.io.File

class BooruGalleryWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (widgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, widgetId)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_WIDGET_NEXT) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_ENTRIES, "[]") ?: "[]"
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                JSONArray()
            }
            if (arr.length() > 1) {
                val cur = prefs.getInt(KEY_INDEX, 0)
                val next = (cur + 1) % arr.length()
                prefs.edit().putInt(KEY_INDEX, next).apply()
            }
            updateAllWidgets(context)
        }
    }

    companion object {
        const val ACTION_WIDGET_NEXT = "com.boorunova.app.WIDGET_NEXT"
        const val PREFS_NAME = "boorunova_widget"
        const val KEY_ENTRIES = "entries_json"
        const val KEY_INDEX = "current_index"
        const val KEY_LOCKED = "locked"

        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, BooruGalleryWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            for (id in ids) {
                updateWidget(context, manager, id)
            }
        }

        private fun updateWidget(
            context: Context,
            manager: AppWidgetManager,
            widgetId: Int,
        ) {
            val views = RemoteViews(context.packageName, R.layout.widget_gallery)
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val locked = prefs.getBoolean(KEY_LOCKED, false)
            val raw = prefs.getString(KEY_ENTRIES, "[]") ?: "[]"
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                JSONArray()
            }

            if (locked || arr.length() == 0) {
                views.setViewVisibility(R.id.widget_image, View.GONE)
                views.setViewVisibility(R.id.widget_next_btn, View.GONE)
                views.setViewVisibility(R.id.widget_placeholder, View.VISIBLE)
                views.setTextViewText(
                    R.id.widget_placeholder,
                    context.getString(
                        if (locked) R.string.widget_locked_placeholder else R.string.widget_empty_placeholder,
                    ),
                )
                views.setTextViewText(R.id.widget_caption, context.getString(R.string.widget_title))

                val openIntent = Intent(context, MainActivity::class.java).apply {
                    action = Intent.ACTION_VIEW
                    data = Uri.parse("boorunova://route/favorites")
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                }
                val pi = PendingIntent.getActivity(
                    context,
                    widgetId,
                    openIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
                views.setOnClickPendingIntent(R.id.widget_root, pi)
                manager.updateAppWidget(widgetId, views)
                return
            }

            val index = prefs.getInt(KEY_INDEX, 0).coerceIn(0, arr.length() - 1)
            val item = arr.optJSONObject(index)
            val imagePath = item?.optString("imagePath", "") ?: ""
            val postId = item?.optString("postId", "") ?: ""
            val serverId = item?.optString("serverId", "") ?: ""
            val caption = item?.optString("caption", "") ?: ""

            val bmp = decodeSampledBitmap(imagePath, maxDim = 720)
            if (bmp != null) {
                views.setImageViewBitmap(R.id.widget_image, bmp)
                views.setViewVisibility(R.id.widget_image, View.VISIBLE)
                views.setViewVisibility(R.id.widget_placeholder, View.GONE)
            } else {
                views.setViewVisibility(R.id.widget_image, View.GONE)
                views.setViewVisibility(R.id.widget_placeholder, View.VISIBLE)
                views.setTextViewText(
                    R.id.widget_placeholder,
                    context.getString(R.string.widget_empty_placeholder),
                )
            }

            views.setTextViewText(
                R.id.widget_caption,
                if (caption.isNotBlank()) caption else context.getString(R.string.widget_title),
            )
            views.setViewVisibility(
                R.id.widget_next_btn,
                if (arr.length() > 1) View.VISIBLE else View.GONE,
            )

            val deepUri = Uri.Builder()
                .scheme("boorunova")
                .authority("widget")
                .appendPath("post")
                .appendQueryParameter("serverId", serverId)
                .appendQueryParameter("id", postId)
                .build()
            val openIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = deepUri
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPi = PendingIntent.getActivity(
                context,
                widgetId,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, openPi)

            val nextIntent = Intent(context, BooruGalleryWidgetProvider::class.java).apply {
                action = ACTION_WIDGET_NEXT
            }
            val nextPi = PendingIntent.getBroadcast(
                context,
                widgetId + 10000,
                nextIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_next_btn, nextPi)

            manager.updateAppWidget(widgetId, views)
        }

        private fun decodeSampledBitmap(path: String, maxDim: Int): Bitmap? {
            if (path.isBlank()) return null
            val file = File(path)
            if (!file.exists() || !file.isFile) return null
            return try {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(path, bounds)
                var sampleSize = 1
                val maxSide = maxOf(bounds.outWidth, bounds.outHeight)
                while (maxSide / (sampleSize * 2) >= maxDim) {
                    sampleSize *= 2
                }
                val opts = BitmapFactory.Options().apply {
                    inSampleSize = sampleSize
                    inPreferredConfig = Bitmap.Config.RGB_565
                }
                BitmapFactory.decodeFile(path, opts)
            } catch (_: Exception) {
                null
            }
        }
    }
}
