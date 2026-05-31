import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Widgets

ColumnLayout {
  id: root
  spacing: Style.marginM
  property var pluginApi
  property real preferredWidth: 560 * Style.uiScaleRatio

  property bool valueShowAlways: pluginApi && pluginApi.pluginSettings.showAlways !== undefined ? pluginApi.pluginSettings.showAlways : false
  property int valueWidgetWidth: pluginApi && pluginApi.pluginSettings.widgetWidth !== undefined ? pluginApi.pluginSettings.widgetWidth : 145
  property bool valueUseFixedWidth: pluginApi && pluginApi.pluginSettings.useFixedWidth !== undefined ? pluginApi.pluginSettings.useFixedWidth : false
  property bool valueShowMusicEffect: pluginApi && pluginApi.pluginSettings.showMusicEffect !== undefined ? pluginApi.pluginSettings.showMusicEffect : true
  property bool valueShowAlbumArt: pluginApi && pluginApi.pluginSettings.showAlbumArt !== undefined ? pluginApi.pluginSettings.showAlbumArt : true
  property bool valueShowProgressRing: pluginApi && pluginApi.pluginSettings.showProgressRing !== undefined ? pluginApi.pluginSettings.showProgressRing : true
  property string valueProgressStyle: pluginApi && pluginApi.pluginSettings.progressStyle !== undefined ? pluginApi.pluginSettings.progressStyle : "ring"

  NText {
    Layout.fillWidth: true
    text: "Custom Media Mini options"
    color: Color.mOnSurfaceVariant
    wrapMode: Text.WordWrap
  }

  NToggle {
    label: "Show widget always"
    description: "Keep the widget visible even when there is no active player or playback is idle."
    checked: root.valueShowAlways
    defaultValue: false
    onToggled: checked => root.valueShowAlways = checked
  }

  NTextInput {
    id: widthInput
    Layout.fillWidth: true
    label: "Widget width"
    description: "Maximum width in pixels. Enable fixed width below to force this exact width."
    placeholderText: "145"
    text: String(root.valueWidgetWidth)
    defaultValue: "145"
    onTextChanged: {
      var parsed = parseInt(text, 10);
      if (!isNaN(parsed))
        root.valueWidgetWidth = parsed;
    }
  }

  NToggle {
    label: "Use fixed width"
    description: "Use the widget width above as a fixed size instead of only as a maximum."
    checked: root.valueUseFixedWidth
    defaultValue: false
    onToggled: checked => root.valueUseFixedWidth = checked
  }

  NDivider {
    Layout.fillWidth: true
    Layout.topMargin: Style.marginS
    Layout.bottomMargin: Style.marginS
  }

  NText {
    Layout.fillWidth: true
    text: "Visual UI"
    color: Color.mPrimary
    font.weight: Style.fontWeightBold
  }

  NToggle {
    label: "Show music background effect"
    description: "Show the audio visualizer/effect behind the text. Disable this to remove the moving music effect."
    checked: root.valueShowMusicEffect
    defaultValue: true
    onToggled: checked => root.valueShowMusicEffect = checked
  }

  NToggle {
    label: "Show album art"
    description: "Show the current track artwork when available."
    checked: root.valueShowAlbumArt
    defaultValue: true
    onToggled: checked => root.valueShowAlbumArt = checked
  }

  NToggle {
    label: "Show media progress"
    description: "Show playback progress in the selected style."
    checked: root.valueShowProgressRing
    defaultValue: true
    onToggled: checked => root.valueShowProgressRing = checked
  }

  NComboBox {
    Layout.fillWidth: true
    visible: root.valueShowProgressRing
    label: "Progress style"
    description: "Choose how playback progress is drawn on the widget."
    model: [
      {
        "key": "ring",
        "name": "Album art ring"
      },
      {
        "key": "bar",
        "name": "Mini progress bar"
      },
      {
        "key": "fill",
        "name": "Capsule background fill"
      },
      {
        "key": "border",
        "name": "Capsule border progress"
      },
      {
        "key": "borderBottom",
        "name": "Capsule border progress (starts below)"
      }
    ]
    currentKey: root.valueProgressStyle
    defaultValue: "ring"
    onSelected: key => root.valueProgressStyle = key
  }

  function saveSettings() {
    if (!pluginApi)
      return;

    pluginApi.pluginSettings.showAlways = root.valueShowAlways;
    pluginApi.pluginSettings.widgetWidth = Math.max(40, parseInt(widthInput.text, 10) || 145);
    pluginApi.pluginSettings.useFixedWidth = root.valueUseFixedWidth;
    pluginApi.pluginSettings.showMusicEffect = root.valueShowMusicEffect;
    pluginApi.pluginSettings.showAlbumArt = root.valueShowAlbumArt;
    pluginApi.pluginSettings.showProgressRing = root.valueShowProgressRing;
    pluginApi.pluginSettings.progressStyle = root.valueProgressStyle;
    pluginApi.saveSettings();
  }
}
