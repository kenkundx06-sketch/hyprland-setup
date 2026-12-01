import QtQuick
import QtQuick.Effects
import qs.modules.common
import qs.modules.common.functions

Item {
    id: root
    required property Item blurSource
    property real cardRadius: 30
    property real topLeftRadius: cardRadius
    property real topRightRadius: cardRadius
    property real bottomRightRadius: cardRadius
    property real bottomLeftRadius: cardRadius
    property color tint: "white"
    property real tintOpacity: 0
    readonly property string tintChoice: Config.options.background.widgets.glass.tint ?? "transparent"
    readonly property bool tintOverride: tintChoice !== "transparent"
    readonly property color baseWashColor: tintOverride ? Appearance.getColorFromName(tintChoice) : tint
    readonly property real baseWashOpacity: tintOverride ? 0.22 : tintOpacity

    // Dock style: MacShell's Dock has its own shader (dockglass.frag) plus a
    // real Gaussian pre-blur of the backdrop, which is what makes it read as
    // Tahoe glass instead of a lightly frosted wallpaper.
    property bool dockStyle: false
    // Pre-blur radius in px. Blurs backdrop with MultiEffect to create true frosted glass.
    property real frost: 22

    // Adaptive contrast. Frosted glass is mostly the wallpaper showing
    // through, so when the backdrop and the theme's text color sit on the
    // same side of the lightness scale (white text over a white wallpaper,
    // or dark text over a dark one) the text disappears. Measure both and
    // add just enough of a dark/light scrim to keep the text readable while
    // still looking like (transparent, blurred) glass rather than a solid
    // slab.
    readonly property bool lightText: Appearance.m3colors.m3onBackground.hslLightness > 0.5
    readonly property real backdropLightness: Appearance.wallpaperLightness
    readonly property bool contrastConflict: (backdropLightness > 0.5) === lightText
    readonly property color scrimColor: lightText ? "#0b0b0d" : "#ffffff"
    readonly property real scrimOpacity: {
        if (!contrastConflict) return 0;
        // Target lightness for the glass surface: far enough from the text
        // color to stay around a 4.5:1 contrast ratio for normal text.
        const target = lightText ? 0.38 : 0.62;
        const scrimL = lightText ? 0.04 : 0.96;
        const a = (target - backdropLightness) / (scrimL - backdropLightness);
        return Math.max(0, Math.min(0.40, a));
    }
    readonly property real washOpacity: Math.max(baseWashOpacity, scrimOpacity)
    readonly property color washColor: {
        if (scrimOpacity <= 0) return baseWashColor;
        // ColorUtils.mix(c1, c2, p) = p*c1 + (1-p)*c2
        const w = Math.min(1, scrimOpacity / washOpacity);
        return ColorUtils.mix(scrimColor, baseWashColor, w);
    }
    // Apple Liquid Glass optical parameters:
    readonly property real rimWidth: dockStyle ? Math.min(height * 0.36, 26) : 24
    readonly property real pull: dockStyle ? 30 : 30
    readonly property real split: dockStyle ? 0.06 : 0.065
    // Blur radius in px
    property real haze: 5.0
    readonly property real vividness: dockStyle ? 1.25 : 1.75
    readonly property real sheen: dockStyle ? 0.09 : 0.55
    property real flareLeft: 0
    property real flareRight: 0
    property real hangLeft: 0
    property real hangRight: 0
    property int edge: 0
    property real trackX: 0
    property real trackY: 0

    // Room around the glass in the backdrop capture. Without it, refraction
    // samples outside the capture rect and gets clamped to its edge, which
    // makes the rim look flat instead of bending the wallpaper.
    readonly property real captureMargin: root.dockStyle
        ? 64
        : Math.ceil(Math.min(64, root.pull * 1.2 + root.haze * 1.6 + 4))

    // Re-render the backdrop capture every frame while the surface is moving,
    // then stop. The backdrop is a still wallpaper, so a live capture on a
    // large surface (the 1100x680 Settings dashboard) means the whole window
    // repaints every frame — 45% of a core on the UHD 620 — for a picture that
    // never changes.
    property bool liveCapture: true
    // The glass itself is a still picture: the wallpaper plus fixed shader
    // parameters. Cache the rendered result in a layer so that a repaint of
    // the window's *content* (a ticking clock, a hover animation, media
    // progress) does not re-run ~48 texture fetches per pixel over the whole
    // surface. Without this the Settings dashboard sat at 25-35% of a core.
    property bool cacheGlass: false
    layer.enabled: root.cacheGlass
    layer.smooth: true

    ShaderEffectSource {
        id: capture
        sourceItem: root.blurSource
        sourceRect: {
            if (!root.blurSource) return Qt.rect(0, 0, 0, 0)
            // mapToItem() một mình KHÔNG phải dependency reactive: QML chỉ
            // tính lại binding khi một property được đọc bên trong thay đổi.
            // Vì vậy Dock giữ mãi rect tính được ở frame đầu (lúc đang thu
            // gọn) và lấy nhầm góc trên-trái của wallpaper -> dock ám đỏ/tím.
            // Đọc x/y của ảnh wallpaper để rect chạy theo cửa sổ khi nó trượt.
            const follow = root.blurSource.x + root.blurSource.y
            const pt = root.mapToItem(root.blurSource, 0, 0)
            const m = root.captureMargin
            let x = pt.x - m
            let y = pt.y - m
            let w = root.width + m * 2
            let h = root.height + m * 2
            if (root.dockStyle) {
                // The Dock widens on every pointer move while icons magnify.
                // Snap the capture to 64 px steps so the pre-blur texture
                // keeps its size instead of being reallocated each frame.
                const S = 64
                const x0 = Math.floor(x / S) * S
                const y0 = Math.floor(y / S) * S
                w = Math.ceil((x + w - x0) / S) * S
                h = Math.ceil((y + h - y0) / S) * S
                x = x0
                y = y0
            }
            const sw = root.blurSource.width
            const sh = root.blurSource.height
            if (x < 0) { w += x; x = 0 }
            if (y < 0) { h += y; y = 0 }
            if (x + w > sw) w = sw - x
            if (y + h > sh) h = sh - y
            return Qt.rect(x + follow * 0, y + follow * 0, Math.max(1, w), Math.max(1, h))
        }
        mipmap: true
        hideSource: false
        live: root.liveCapture
        visible: false
        // The texture is only the sourceRect; give the item that size too, so
        // anything that consumes it as an item (the Dock pre-blur MultiEffect)
        // draws it 1:1 instead of stretched over the whole wallpaper.
        width: capture.sourceRect.width
        height: capture.sourceRect.height
    }

    // ── Dock pre-blur ────────────────────────────────────────────────────
    // MacShell blurs the captured backdrop with MultiEffect and feeds the
    // blurred texture to the glass shader. That Gaussian pass is what gives
    // the Dock its frosted look; the shader's own taps then only smooth the
    // refraction.
    //
    // `capture` is a ShaderEffectSource whose texture is only its sourceRect.
    // The MultiEffect below is sized from that sourceRect so it blurs the
    // captured region at 1:1 instead of rendering a wallpaper-sized quad.
    readonly property bool preBlurOn: frost > 0.5

    MultiEffect {
        id: preBlurFx
        visible: false
        source: root.preBlurOn ? capture : null
        width: capture.sourceRect.width
        height: capture.sourceRect.height
        blurEnabled: root.preBlurOn
        blurMax: 64
        blur: Math.min(1.0, root.frost / 64.0)
        autoPaddingEnabled: false
    }

    ShaderEffectSource {
        id: preBlurOut
        visible: false
        live: root.preBlurOn
        sourceItem: root.preBlurOn ? preBlurFx : null
    }

    // Where the glass top-left sits inside the (padded) capture rect.
    readonly property point captureOffset: {
        if (!root.blurSource) return Qt.point(0, 0)
        // Cùng lý do với sourceRect: đọc x/y để binding chạy lại khi ảnh nền
        // di chuyển theo cửa sổ (mapToItem tự nó không reactive).
        const follow = root.blurSource.x + root.blurSource.y
        const pt = root.mapToItem(root.blurSource, 0, 0)
        const r = capture.sourceRect
        return Qt.point(pt.x - r.x + follow * 0, pt.y - r.y + follow * 0)
    }

    ShaderEffect {
        anchors.fill: parent
        visible: root.blurSource !== null && root.width > 0 && root.height > 0

        property var backdrop: root.preBlurOn ? preBlurOut : capture
        property vector2d size: Qt.vector2d(width, height)
        property vector4d radii: Qt.vector4d(root.topLeftRadius, root.topRightRadius, root.bottomRightRadius, root.bottomLeftRadius)
        property real rimWidth: root.rimWidth
        property real pull: root.pull
        property real split: root.split
        property real haze: root.haze
        property real vividness: root.vividness
        property real sheen: root.sheen
        property vector2d flares: Qt.vector2d(root.flareLeft, root.flareRight)
        property vector2d hangs: Qt.vector2d(root.hangLeft, root.hangRight)
        property real edge: root.edge
        property color wash: Qt.rgba(root.washColor.r, root.washColor.g, root.washColor.b, root.washOpacity)
        property real dark: Appearance.m3colors.darkmode ? 1 : 0
        property vector2d srcSize: Qt.vector2d(Math.max(1, capture.sourceRect.width), Math.max(1, capture.sourceRect.height))
        property vector2d srcOffset: Qt.vector2d(root.captureOffset.x, root.captureOffset.y)

        fragmentShader: root.dockStyle
            ? Qt.resolvedUrl("shaders/dockLens.frag.qsb")
            : Qt.resolvedUrl("shaders/liquidLens.frag.qsb")
    }
}
