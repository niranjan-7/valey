import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/security/secure_pdf.dart';
import '../../../data/database/document_store.dart';
import '../../../data/models/vault_document.dart';

/// Shows an attached PDF or image, decrypted in memory only.
///
/// Nothing is written to disk. The decrypted bytes live in this screen's
/// state and are released when it closes, which also happens automatically
/// when the vault locks (the app closes every open screen).
class DocumentViewerScreen extends StatefulWidget {
  const DocumentViewerScreen({super.key, required this.document});

  final VaultDocument document;

  @override
  State<DocumentViewerScreen> createState() => _DocumentViewerScreenState();
}

class _DocumentViewerScreenState extends State<DocumentViewerScreen> {
  MemoryImage? _imageProvider;
  SecurePdfSession? _pdf;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final doc = widget.document;
      final bytes = await DocumentStore.instance.loadDecryptedDocument(doc);
      if (!mounted) return;
      if (doc.isPdf) {
        final session = await SecurePdfSession.open(bytes);
        if (!mounted) {
          await session.close();
          return;
        }
        setState(() {
          _pdf = session;
          _loading = false;
        });
      } else {
        setState(() {
          _imageProvider = MemoryImage(bytes);
          _loading = false;
        });
      }
    } on PdfOpenException catch (e) {
      _fail(e.message);
    } on StateError {
      _fail('Valey is locked. Unlock it and try again.');
    } catch (_) {
      _fail('This file can\'t be opened. It may be missing or damaged.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _pdf?.close();
    // Drop the decoded image from Flutter's in-memory image cache too.
    _imageProvider?.evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(widget.document.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Colors.lightBlueAccent))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                  ),
                )
              : _pdf != null
                  ? _PdfPages(session: _pdf!)
                  : InteractiveViewer(
                      minScale: 1,
                      maxScale: 5,
                      child: Center(child: Image(image: _imageProvider!, fit: BoxFit.contain)),
                    ),
    );
  }
}

/// Vertical list of PDF pages, each rendered on demand as the user scrolls.
class _PdfPages extends StatefulWidget {
  const _PdfPages({required this.session});

  final SecurePdfSession session;

  @override
  State<_PdfPages> createState() => _PdfPagesState();
}

class _PdfPagesState extends State<_PdfPages> {
  /// Rendered pages. Kept for smooth scrolling; dropped with this screen.
  final Map<int, Future<Uint8List>> _pages = {};

  Future<Uint8List> _page(int index, int widthPx) =>
      _pages.putIfAbsent(index, () => widget.session.renderPage(index, widthPx));

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Render at screen resolution so text stays sharp.
    final widthPx = (media.size.width * media.devicePixelRatio).round();
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      itemCount: widget.session.pageCount,
      itemBuilder: (context, i) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: FutureBuilder<Uint8List>(
          future: _page(i, widthPx),
          builder: (context, snap) {
            if (snap.hasData) {
              return Image.memory(snap.data!, fit: BoxFit.fitWidth, gaplessPlayback: true);
            }
            if (snap.hasError) {
              return const SizedBox(
                height: 120,
                child: Center(
                  child: Text('Couldn\'t show this page', style: TextStyle(color: Colors.white54)),
                ),
              );
            }
            // A4-shaped placeholder until the page arrives.
            return AspectRatio(
              aspectRatio: 1 / 1.414,
              child: ColoredBox(
                color: Colors.white10,
                child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            );
          },
        ),
      ),
    );
  }
}
