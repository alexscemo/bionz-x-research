import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/mods_models.dart';
import '../onboarding/camera_catalog.dart';
import '../onboarding/setup_store.dart';
import '../services/mods_bridge.dart';
import '../services/phone_mods_bridge.dart';
import '../ui/lab_widgets.dart';
import '../ui/mods_labels.dart';
import '../ui/mods_widgets.dart';
import '../ui/tokens.dart';
import 'mods_camera_choice.dart';
import 'mods_catalog.dart';
import 'mods_guides.dart';
import 'mods_phone_install.dart';
import 'phone_mods_controller.dart';

/// Keeps the Mods tab's state while other tabs are shown: the catalog
/// (loaded once), the last camera check, and the camera the tab is for.
class ModsController extends ChangeNotifier {
  ModsController(
    this.bridge, {
    Future<ModsCatalog> Function()? loadCatalog,
    PhoneModsController? phoneMods,
  }) : _loadCatalog = loadCatalog ?? ModsCatalog.load,
       phoneMods =
           phoneMods ?? PhoneModsController(const PlatformPhoneModsBridge()) {
    this.phoneMods.addListener(_notify);
  }

  final ModsBridge bridge;
  final Future<ModsCatalog> Function() _loadCatalog;

  /// Several mods at once from the phone, and the custom .mod files.
  final PhoneModsController phoneMods;

  ModsCatalog? catalog;

  /// Last answer, or null until the first one.
  ModsCameraStatus? status;

  /// A look at the cable or a check of the camera is running.
  bool scanning = false;

  /// "Check the camera" is running: the camera is being read over USB (a
  /// look at the cable alone is not a check).
  bool reading = false;

  /// The camera the owner picked, or the one the last check read.
  ModsChoice? _picked;

  /// The app's camera (chosen in the setup, and its build when the app read
  /// it): the tab's camera until one is picked or read.
  ModsChoice _app = ModsChoice(CameraCatalog.defaultModel.code);

  Future<void>? _catalogLoad;
  StreamSubscription<void>? _usbChanges;
  bool _peekAfterScan = false;
  bool _disposed = false;

  /// The camera the tab is for: everything on it follows this body and
  /// build.
  ModsChoice get choice => _picked ?? _app;

  /// The camera plugged in, as its last check read it (its build when the
  /// phone recognised it); null when none was read.
  ModsChoice? get plugged {
    final s = status;
    if (s == null || !s.connected) return null;
    final facts = s.usb?.camera;
    final model = facts != null && facts.model.isNotEmpty
        ? facts.model
        : s.model;
    if (model == null || model.isEmpty) return null;
    final build = facts?.buildStatus == BuildStatus.known ? facts?.build : null;
    return ModsChoice(model, build);
  }

  /// A camera is on the cable, read or not.
  bool get isPlugged => status?.connected ?? false;

  /// The last check read a build the phone does not know (never guessed).
  bool get _buildUnrecognised =>
      status?.usb?.camera?.buildStatus == BuildStatus.unknown;

  /// No camera was read, or the one read is the one on screen: the same
  /// body, and the same build when the check read one.
  bool get matchesPlugged {
    final p = plugged;
    if (p == null) return true;
    if (p.model != choice.model) return false;
    if (p.build != null) return p.build == choice.build;
    return !_buildUnrecognised || choice.build == null;
  }

  /// [camera] is the one plugged in (as far as the check tells).
  bool isPluggedIn(ModsChoice camera) {
    final p = plugged;
    if (p == null || p.model != camera.model) return false;
    return p.build == camera.build || (p.build == null && camera == choice);
  }

  /// The last check says the phone can install on this camera (see
  /// CameraScan.installReady), it is the camera on screen, and nothing else
  /// runs on it.
  bool get canInstallMods =>
      !scanning &&
      !phoneMods.installing &&
      matchesPlugged &&
      (status?.usb?.installReady ?? false);

  /// The catalog of the camera on screen; null for a body without mods.
  ModsTarget? get target => catalog?.exactly(choice.model);

  /// The phone has files for the catalog on screen (its manifest serves
  /// this body): its mods get a tick.
  bool get onPhone {
    final t = target;
    return t != null && phoneMods.manifest?.forModel(t.model) != null;
  }

  /// The phone can install something on the camera on screen: one of its
  /// mods, or one of the owner's own .mod files.
  bool get hasInstallable {
    final t = target;
    if (t == null || !onPhone || !phoneMods.loaderPublished) return false;
    return t.mods.any((m) => phoneMods.installable(m.id)) ||
        phoneMods.state.custom.isNotEmpty;
  }

  /// Every body and build the phone has mods for, in the manifest's order,
  /// then the catalog's other bodies.
  List<ModsChoice> get choices {
    final out = <ModsChoice>[];
    final models = <String>{};
    for (final t in phoneMods.manifest?.targets ?? const []) {
      models.add(t.model);
      for (final b in t.builds) {
        out.add(ModsChoice(t.model, b.isEmpty ? null : b));
      }
    }
    for (final t in catalog?.targets ?? const <ModsTarget>[]) {
      if (models.add(t.model)) out.add(ModsChoice(t.model));
    }
    return out;
  }

  /// The app's camera, from the setup: it is the tab's camera until one is
  /// picked or read, and a new one there (changed in Settings) replaces an
  /// older pick. Called while building: it does not notify.
  void noteAppCamera(String model, String? build) {
    final app = ModsChoice(model, build);
    if (app == _app) return;
    final picked = _picked;
    if (app.model != _app.model &&
        picked != null &&
        picked.model != model &&
        plugged == null) {
      _picked = null;
    }
    _app = app;
  }

  /// The owner picked [camera] at the top of the tab.
  void choose(ModsChoice camera) {
    if (camera == choice) return;
    _picked = camera;
    _notify();
  }

  /// Keeps the phone's ticks in step with the camera on screen and the
  /// last check, before the list and the install bar are built. It does not
  /// notify (called while building).
  void syncPhoneMods() {
    final t = target;
    if (t == null || !onPhone) return;
    phoneMods.noteTarget(t.model);
    phoneMods.chosenBuild = choice.build;
    final p = plugged;
    if (p == null || p.model == t.model) phoneMods.noteCameraRead(status?.usb);
    phoneMods.applyDefaults(t.mods);
  }

  /// Called when the tab shows: loads the catalog once, looks at the
  /// camera without reading it, and follows the cable from then on.
  void open() {
    phoneMods.open();
    _catalogLoad ??= _loadCatalog()
        .catchError((Object _) => const ModsCatalog([]))
        .then((c) {
          catalog = c;
          _notify();
        });
    _usbChanges ??= bridge.changes.listen((_) {
      if (scanning) {
        _peekAfterScan = true;
      } else {
        _read(bridge.peek);
      }
    });
    _read(bridge.peek);
  }

  /// "Check the camera": the read-only camera check.
  Future<void> scan() => _read(bridge.scanCamera, check: true);

  /// "Share install reports": shares what the phone kept; how many files.
  Future<int> exportReceipts() => bridge.exportReceipts();

  /// A failed read reads as "no camera", as the Mod Manager's
  /// detect_camera() does. A camera read becomes the one on screen.
  Future<void> _read(
    Future<ModsCameraStatus> Function() read, {
    bool check = false,
  }) async {
    if (scanning) return;
    scanning = true;
    reading = check;
    _notify();
    try {
      status = await read();
    } catch (_) {
      status = ModsCameraStatus.offline;
    } finally {
      scanning = false;
      reading = false;
      _follow();
      _notify();
    }
    if (_peekAfterScan && !_disposed) {
      _peekAfterScan = false;
      await _read(bridge.peek);
    }
  }

  /// A camera read becomes the one on screen. A check that did not read
  /// the build (no USB helper yet) keeps the build already known for that
  /// body; one that read a build the phone does not know keeps none.
  void _follow() {
    final p = plugged;
    if (p == null) return;
    final keep =
        p.build == null && !_buildUnrecognised && choice.model == p.model
        ? choice.build
        : null;
    _picked = ModsChoice(p.model, p.build ?? keep);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _usbChanges?.cancel();
    phoneMods.removeListener(_notify);
    phoneMods.dispose();
    super.dispose();
  }
}

/// Mods: install camera mods from the phone, on one screen that follows
/// one camera and build (the chip at the top changes it). The mods ready
/// for it, the ones not yet and why, the owner's own .mod file, and a bar
/// fixed at the bottom whose one action says what happens next ("Check the
/// camera", then "Install 2 mods on the A6400"). How it works, the camera's
/// state in full and the technical details are in a sheet.
class ModsTab extends StatefulWidget {
  const ModsTab({super.key, required this.controller});

  final ModsController controller;

  @override
  State<ModsTab> createState() => _ModsTabState();
}

class _ModsTabState extends State<ModsTab> {
  ModsController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.open();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (ctx, _) {
        final setup = SetupScope.maybeOf(ctx);
        final camera = setup?.camera ?? CameraCatalog.defaultModel;
        final read = setup?.detected;
        _c.noteAppCamera(
          camera.code,
          read != null && read.modelCode == camera.code && read.build.isNotEmpty
              ? read.build
              : null,
        );
        // The ticks in step before the list and the bar read them.
        _c.syncPhoneMods();
        return Column(
          children: [
            Expanded(
              child: ListView(
                key: const ValueKey('modsScroll'),
                padding: const EdgeInsets.fromLTRB(
                  Space.gutter,
                  Space.sm,
                  Space.gutter,
                  Space.xl,
                ),
                children: [
                  MaxWidth(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Header(controller: _c),
                        ModsNotices(controller: _c),
                        // One kind of mod for now: the tabs show from two.
                        ModsSegments(
                          labels: [ctx.l10n.modsTabUntilOff],
                          selected: 0,
                          onSelected: (_) {},
                        ),
                        ModsMods(controller: _c),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            ModsInstallBar(controller: _c),
          ],
        );
      },
    );
  }
}

/// "Mods", the camera chip on the right, and "How it works" under it.
class _Header extends StatelessWidget {
  const _Header({required this.controller});

  final ModsController controller;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Semantics(
              header: true,
              child: Text(l.modsTitle, style: LabType.headline),
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: ModsCameraChip(controller: controller),
              ),
            ),
          ],
        ),
        TextLink(
          '${l.modsHelpTitle} ›',
          key: const ValueKey('modsHelp'),
          onTap: () => openModsHelp(context, controller),
        ),
      ],
    );
  }
}

/// What needs the owner's eye before the list, at most a few short blocks:
/// the card warning whenever a camera is plugged in, or why a plugged
/// camera was left alone, needs a one-time setup or cannot take mods. A
/// camera that is not plugged in needs none.
class ModsNotices extends StatelessWidget {
  const ModsNotices({super.key, required this.controller});

  final ModsController controller;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = controller.status;
    final phase = ModsPhase.of(s);
    final stage = s?.usb?.stage;
    final stopped =
        phase == ModsPhase.attached && stage != null && stage != 'not_read';
    final name = s?.model == null ? null : modsCameraName(s!.model!);
    final blocks = <Widget>[
      if (stopped && stage == 'card_mounted')
        _Notice(
          key: const ValueKey('modsCardMounted'),
          color: LabColors.danger,
          title: l.modsStateCardMounted,
          body: l.modsStage(stage),
        )
      else ...[
        if (controller.isPlugged)
          _Notice(
            key: const ValueKey('modsAndroidWarning'),
            color: LabColors.warning,
            body: l.usbSafetyFormatShort,
          ),
        if (stopped)
          _Notice(
            key: const ValueKey('modsStopped'),
            color: LabColors.danger,
            body: l.modsStage(stage),
          ),
      ],
      // A body the phone cannot install on yet says so in its list.
      if (phase == ModsPhase.found &&
          controller.onPhone &&
          controller.phoneMods.loaderPublished)
        _Notice(
          key: const ValueKey('modsNeedsSetup'),
          color: LabColors.warning,
          title: l.modsHeadline(phase, s?.model),
          body: l.modsStateFoundHint,
          link: '${l.modsHowTo} ›',
          onLink: () => openModsHelp(context, controller),
        ),
      if (phase == ModsPhase.blocked)
        _Notice(
          color: LabColors.danger,
          title: l.modsHeadline(phase, s?.model),
          body: l.modsStateBlockedHint,
        ),
      if (phase == ModsPhase.unavailable)
        _Notice(
          key: const ValueKey('modsUsbUnavailable'),
          color: LabColors.danger,
          title: l.modsStateUnavailable,
          body: l.modsStateUnavailableHint,
        ),
      if (phase == ModsPhase.unsupported && name == null)
        _Notice(
          color: LabColors.danger,
          title: l.modsHeadline(phase, null),
          body: l.modsStateUnsupportedHint,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final b in blocks) ...[const SizedBox(height: Space.xs), b],
      ],
    );
  }
}

/// A short block with a coloured rule: amber to read, red when the phone
/// stopped.
class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.color,
    required this.body,
    this.title,
    this.link,
    this.onLink,
  });

  final Color color;
  final String? title;
  final String body;
  final String? link;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: ModsRuleBlock(
      color: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title case final t?) ...[
            Text(t, style: LabType.label.copyWith(color: color)),
            const SizedBox(height: 2),
          ],
          Text(
            body,
            style: LabType.body.copyWith(
              color: title == null ? color : LabColors.ink,
              fontWeight: title == null ? FontWeight.w700 : null,
            ),
          ),
          if (link case final text?)
            TextLink(
              text,
              key: const ValueKey('modsNoticeLink'),
              onTap: onLink,
            ),
        ],
      ),
    ),
  );
}

/// The kinds of mods as tabs ("Until switched off" first). Hidden while
/// there is only one kind.
class ModsSegments extends StatelessWidget {
  const ModsSegments({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    if (labels.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: Container(
        padding: const EdgeInsets.all(Space.xxs),
        color: LabColors.sunken,
        child: Row(
          children: [
            for (final (i, label) in labels.indexed)
              Expanded(
                child: Semantics(
                  selected: i == selected,
                  button: true,
                  child: Material(
                    color: i == selected
                        ? LabColors.surface
                        : Colors.transparent,
                    child: InkWell(
                      key: ValueKey('modsSegment-$i'),
                      onTap: () => onSelected(i),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Center(
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            style: LabType.label.copyWith(
                              color: i == selected
                                  ? LabColors.ink
                                  : LabColors.inkSoft,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The Mod Manager's sidebar note "Safe by default": what can be undone.
class ModsSafeNote extends StatelessWidget {
  const ModsSafeNote({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: const BoxDecoration(color: LabColors.sunken),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.modsSafeTitle, style: LabType.label),
          const SizedBox(height: Space.xxs),
          Text(
            l.modsSafeBody,
            style: LabType.caption.copyWith(color: LabColors.inkSoft),
          ),
        ],
      ),
    );
  }
}
