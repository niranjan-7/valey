import 'dart:ui' as ui;

/// Loads and caches compiled Impeller/Skia FragmentPrograms for card surfaces.
///
/// Safe in headless widget tests: if runtime shaders cannot be loaded in the
/// current environment, [cardFoilProgram] remains `null` and painters gracefully
/// fall back to deterministic Canvas gradient rendering.
class CardShaderCache {
  CardShaderCache._();

  static final CardShaderCache instance = CardShaderCache._();

  ui.FragmentProgram? _cardFoilProgram;
  Future<ui.FragmentProgram?>? _loadingFuture;

  /// Returns the cached card foil shader program, or `null` if not yet loaded
  /// or unsupported in the active test runtime.
  ui.FragmentProgram? get cardFoilProgram => _cardFoilProgram;

  /// Preloads `assets/shaders/card_foil.frag` once across the app lifecycle.
  Future<ui.FragmentProgram?> ensureLoaded() {
    if (_cardFoilProgram != null) {
      return Future.value(_cardFoilProgram);
    }
    return _loadingFuture ??= _loadInternal();
  }

  Future<ui.FragmentProgram?> _loadInternal() async {
    try {
      final program = await ui.FragmentProgram.fromAsset(
        'assets/shaders/card_foil.frag',
      );
      _cardFoilProgram = program;
      return program;
    } catch (_) {
      // Headless widget tests or platforms without FragmentProgram fall back cleanly.
      return null;
    }
  }
}
