import 'package:denial_desktop/src/desktop/desktop_pixel_alignment.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';

DenialSurfaceLayer layer(
  int id, {
  bool opaque = true,
  double opacity = 1,
  double width = 100,
  double x = 0,
  double y = 0,
  double height = 80,
  bool popup = false,
}) => DenialSurfaceLayer(
  surfaceId: id,
  parentSurfaceId: id == 1 ? 0 : 1,
  popupRootSurfaceId: popup ? id : 0,
  role: popup
      ? DenialSurfaceRole.popup
      : id == 1
      ? DenialSurfaceRole.root
      : DenialSurfaceRole.subsurface,
  textureId: id,
  width: 100,
  height: 80,
  surfaceX: x,
  surfaceY: y,
  surfaceWidth: width,
  surfaceHeight: height,
  textureSourceX: 0,
  textureSourceY: 0,
  textureSourceWidth: 100,
  textureSourceHeight: 80,
  transform: 0,
  scale120: 120,
  compositionOrder: id,
  opaque: opaque,
  opacity: opacity,
);

DenialWindow window(
  List<DenialSurfaceLayer> layers, {
  DenialClientTexture? client,
}) => DenialWindow(
  objectId: 1,
  objectKind: 'root_surface',
  surfaceId: 1,
  windowId: 1,
  textureId: 1,
  title: '',
  appId: 'test',
  width: 100,
  height: 80,
  surfaceX: 0,
  surfaceY: 0,
  surfaceWidth: 100,
  surfaceHeight: 80,
  textureSourceX: 0,
  textureSourceY: 0,
  textureSourceWidth: 100,
  textureSourceHeight: 80,
  geometryX: 0,
  geometryY: 0,
  geometryWidth: 100,
  geometryHeight: 80,
  monitorId: 1,
  transform: 0,
  scale120: 120,
  surfaceLayers: layers,
  clientTexture: client,
);

void main() {
  test('native client image selects one texture and preserves input and popup tree', () {
    const client = DenialClientTexture(
      textureId: 1 << 62,
      width: 126,
      height: 101,
      sourceWidth: 125.25,
      sourceHeight: 100.5,
    );
    final app = window([
      layer(1, opaque: false),
      layer(2, opacity: 0.6),
      layer(3, popup: true),
    ], client: client);
    final texture = singleWindowPlaneTexture(app)!;
    expect(texture.id, client.textureId);
    expect(texture.bufferSize, const Size(126, 101));
    expect(texture.source, const Rect.fromLTWH(0, 0, 125.25, 100.5));
    expect(texture.opacity, 1);
    expect(texture.transform, 0);
    expect(app.mainVisibleSurfaceIds, [1, 2]);
    expect(app.popupSurfaceLayers.single.surfaceId, 3);
    final original = window(app.surfaceLayers);
    expect(singleWindowPlaneTexture(original), isNull);
    expect(app.hasSameSceneDescriptionAs(original), isFalse);
  });

  test(
    'opaque child selects direct texture and stops sampling covered root',
    () {
      final app = window([layer(1), layer(2)]);
      expect(singleWindowPlaneTexture(app)!.id, 2);
      expect(app.mainVisibleSurfaceIds, [2]);
      expect(app.surfaceLayers.map((layer) => layer.surfaceId), [1, 2]);
    },
  );
  test('partial or translucent children keep the composed path', () {
    for (final child in [
      layer(2, opaque: false),
      layer(2, opacity: 0.5),
      layer(2, width: 50),
    ]) {
      final app = window([layer(1), child]);
      expect(singleWindowPlaneTexture(app), isNull);
      expect(app.mainVisibleSurfaceIds, [1, 2]);
    }
  });
  test('opaque base with interior children can draw directly', () {
    bool direct(List<DenialSurfaceLayer> layers, {bool backdrop = false}) {
      final app = window(layers);
      return canDrawWindowLayersDirectly(
        window: app,
        layers: app.paintedMainSurfaceLayers,
        content: const Rect.fromLTWH(1, 1, 100, 80),
        radius: 8,
        frameWidth: 1,
        presentationScale: 1,
        hasBackdrop: backdrop,
      );
    }

    final interior = layer(2, x: 12, y: 12, width: 40, height: 40);
    expect(direct([layer(1), interior]), isTrue);
    expect(direct([layer(1, opaque: false), interior]), isFalse);
    expect(direct([layer(1), interior], backdrop: true), isFalse);
    expect(direct([layer(1), layer(2, width: 40)]), isFalse);
    expect(
      direct([
        layer(1),
        layer(2, x: 12, y: 12, width: 40, height: 40, opacity: 0.5),
      ]),
      isTrue,
    );
  });

  test('popups do not occlude the main window and retain sampling', () {
    final app = window([layer(1), layer(2, popup: true)]);
    expect(singleWindowPlaneTexture(app)!.id, 1);
    expect(app.mainVisibleSurfaceIds, [1]);
    expect(app.visibleSurfaceIds, [1, 2]);
  });
  test('uncovering or changing alpha restores lower-layer sampling', () {
    final covered = window([layer(1), layer(2)]);
    final uncovered = window([layer(1), layer(2, opacity: 0.5)]);
    expect(covered.mainVisibleSurfaceIds, [2]);
    expect(uncovered.mainVisibleSurfaceIds, [1, 2]);
    expect(singleWindowPlaneTexture(uncovered), isNull);
  });

  test(
    'fractional-scale CSD shadow windows stay 1:1 pixel-aligned across widths and scales',
    () {
      for (final scale in <double>[1.1, 1.25, 4 / 3, 1.5, 1.75, 2.25]) {
        for (final shadow in <int>[0, 13, 14, 25, 26]) {
          for (var w = 800; w < 816; w++) {
            const h = 600;
            final surfW = (w + 2 * shadow).toDouble();
            final surfH = (h + 2 * shadow).toDouble();
            final alignedW = (w * scale).roundToDouble() / scale;
            final alignedH = (h * scale).roundToDouble() / scale;
            final content = Rect.fromLTWH(0, 0, alignedW, alignedH);
            final globalOrigin = Offset(
              (137 * scale).roundToDouble() / scale,
              (83 * scale).roundToDouble() / scale,
            );
            for (final bufW in <double>[
              (surfW * scale).roundToDouble(),
              (surfW * scale).ceilToDouble(),
            ]) {
              final bufH = (surfH * scale).roundToDouble();
              final dest = Rect.fromLTWH(
                -shadow / w,
                -shadow / h,
                surfW / w,
                surfH / h,
              );
              final target = Rect.fromLTWH(
                content.left + dest.left * content.width,
                content.top + dest.top * content.height,
                dest.width * content.width,
                dest.height * content.height,
              );
              final geometry = windowPlaneTextureGeometry(
                texture: WindowPlaneTexture(
                  id: 1,
                  bufferSize: Size(bufW, bufH),
                  source: Rect.fromLTWH(0, 0, bufW, bufH),
                  destination: dest,
                ),
                target: target,
                clipBounds: content,
                requested: FilterQuality.none,
                presentationScale: scale,
                globalOrigin: globalOrigin,
                localTargetOrigin: target.topLeft,
              );
              expect(
                geometry.filterQuality,
                FilterQuality.none,
                reason:
                    'scale=$scale shadow=$shadow w=$w bufW=$bufW should stay native',
              );
              expect(
                geometry.bounds.width * scale,
                closeTo(bufW, 1e-6),
              );
              final placedX =
                  (globalOrigin.dx + geometry.transform.storage[12]) * scale;
              expect(
                (placedX - placedX.roundToDouble()).abs(),
                lessThan(1e-4),
                reason:
                    'scale=$scale shadow=$shadow w=$w placedX=$placedX must land on integer physical pixel',
              );
              final placedRight = placedX + bufW;
              final contentLeft = globalOrigin.dx * scale;
              final contentRight = (globalOrigin.dx + content.width) * scale;
              expect(placedX, lessThanOrEqualTo(contentLeft + 0.01));
              expect(placedRight, greaterThanOrEqualTo(contentRight - 0.01));
            }
          }
        }
      }
    },
  );

  test(
    'preferredContentDevicePixels matches client-rounded and Xwayland fractional widths',
    () {
      // Xwayland 1.25x: 1002 physical px -> logical 802 -> round(802*1.25)=1003,
      // but committed buffer is 1002.
      final x11Layer = DenialSurfaceLayer(
        surfaceId: 1,
        parentSurfaceId: 0,
        popupRootSurfaceId: 0,
        role: DenialSurfaceRole.root,
        textureId: 1,
        width: 1002,
        height: 752,
        surfaceX: 0,
        surfaceY: 0,
        surfaceWidth: 802,
        surfaceHeight: 602,
        textureSourceX: 0,
        textureSourceY: 0,
        textureSourceWidth: 1002,
        textureSourceHeight: 752,
        transform: 0,
        scale120: 120,
        compositionOrder: 0,
        opaque: true,
      );
      final app = DenialWindow(
        objectId: 1,
        objectKind: 'root_surface',
        surfaceId: 1,
        windowId: 1,
        textureId: 1,
        title: '',
        appId: 'x11-test',
        width: 1002,
        height: 752,
        surfaceX: 0,
        surfaceY: 0,
        surfaceWidth: 802,
        surfaceHeight: 602,
        textureSourceX: 0,
        textureSourceY: 0,
        textureSourceWidth: 1002,
        textureSourceHeight: 752,
        geometryX: 0,
        geometryY: 0,
        geometryWidth: 802,
        geometryHeight: 602,
        monitorId: 1,
        transform: 0,
        scale120: 120,
        surfaceLayers: [x11Layer],
      );
      expect(app.preferredContentDevicePixels(1.25), const Size(1002, 752));
      // 2x integer-scaled buffer on 1.25x display is NOT native.
      expect(app.preferredContentDevicePixels(1.75), isNull);
    },
  );

  test(
    'live resize advances strictly monotonically and stale buffers never latch frame size',
    () {
      const scale = 1.25;
      // Simulate a ceil(W * 1.25) client committed at 801x600 (1002x750 px).
      final staleLayer = DenialSurfaceLayer(
        surfaceId: 1,
        parentSurfaceId: 0,
        popupRootSurfaceId: 0,
        role: DenialSurfaceRole.root,
        textureId: 1,
        width: 1002,
        height: 750,
        surfaceX: 0,
        surfaceY: 0,
        surfaceWidth: 801,
        surfaceHeight: 600,
        textureSourceX: 0,
        textureSourceY: 0,
        textureSourceWidth: 1002,
        textureSourceHeight: 750,
        transform: 0,
        scale120: 150,
        compositionOrder: 0,
        opaque: true,
      );
      final staleWindow = DenialWindow(
        objectId: 1,
        objectKind: 'root_surface',
        surfaceId: 1,
        windowId: 1,
        textureId: 1,
        title: '',
        appId: 'ceil-app',
        width: 1002,
        height: 750,
        surfaceX: 0,
        surfaceY: 0,
        surfaceWidth: 801,
        surfaceHeight: 600,
        textureSourceX: 0,
        textureSourceY: 0,
        textureSourceWidth: 1002,
        textureSourceHeight: 750,
        geometryX: 0,
        geometryY: 0,
        geometryWidth: 801,
        geometryHeight: 600,
        monitorId: 1,
        transform: 0,
        scale120: 150,
        surfaceLayers: [staleLayer],
      );

      // Matching target content size yields the committed ceil pixel size at rest;
      // any newer resized target logical size rejects the stale buffer.
      expect(
        staleWindow.preferredContentDevicePixels(
          scale,
          targetContentSize: const Size(801, 600),
        ),
        const Size(1002, 750),
      );
      for (final newW in [800.0, 802.0, 803.0, 804.0]) {
        expect(
          staleWindow.preferredContentDevicePixels(
            scale,
            targetContentSize: Size(newW, 600),
          ),
          isNull,
          reason: 'stale 801 buffer must not latch target width $newW',
        );
      }

      // Stepping across 800..816 logical px during active resize (preferred = null)
      // advances strictly monotonically by +1 or +2 physical pixels every step.
      double? prevPhysW;
      for (var w = 800; w <= 816; w++) {
        final aligned = desktopPixelAlignedWindowFrame(
          frame: Rect.fromLTWH(100, 100, w.toDouble(), 600),
          contentInsets: EdgeInsets.zero,
          devicePixelRatio: scale,
          enabled: true,
          alignSize: true,
          preferredContentDevicePixels: null,
        );
        final physW = (aligned.width * scale).roundToDouble();
        if (prevPhysW != null) {
          final delta = physW - prevPhysW;
          expect(
            delta,
            inInclusiveRange(1.0, 2.0),
            reason: 'w=$w physical width $physW vs prev $prevPhysW',
          );
        }
        prevPhysW = physW;
      }
    },
  );
}
