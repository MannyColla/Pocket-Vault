import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'services/ocr_service.dart';
import 'services/pdf_export_service.dart';
import 'services/vault_db_service.dart';
import 'services/vault_security_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PocketVaultApp());
}

class PocketVaultApp extends StatelessWidget {
  const PocketVaultApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pocket Vault',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F766E),
          brightness: Brightness.dark,
        ),
      ),
      home: const VaultLockScreen(),
    );
  }
}

class VaultLockScreen extends StatefulWidget {
  const VaultLockScreen({super.key});

  @override
  State<VaultLockScreen> createState() => _VaultLockScreenState();
}

class _VaultLockScreenState extends State<VaultLockScreen> {
  final VaultSecurityService _security = VaultSecurityService();
  final VaultDbService _db = VaultDbService();
  bool _isUnlocking = false;
  String _statusMessage = 'Vault locked with AES-256 encryption';

  @override
  void initState() {
    super.initState();
    _unlockVault();
  }

  Future<void> _unlockVault() async {
    if (_isUnlocking) return;
    setState(() {
      _isUnlocking = true;
      _statusMessage = 'Verifying biometrics...';
    });

    final authenticated = await _security.authenticateUser();
    if (!authenticated) {
      setState(() {
        _isUnlocking = false;
        _statusMessage = 'Authentication failed. Tap below to retry.';
      });
      return;
    }

    final masterKey = await _security.getOrCreateMasterKey();
    await _db.init(masterKey);

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => VaultHomeScreen(security: _security, db: _db),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.shield_outlined, size: 72, color: Colors.tealAccent),
              const SizedBox(height: 20),
              const Text(
                'Offline Document Vault',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                _statusMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: _isUnlocking ? null : _unlockVault,
                icon: const Icon(Icons.fingerprint),
                label: const Text('Unlock Vault'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class VaultHomeScreen extends StatefulWidget {
  final VaultSecurityService security;
  final VaultDbService db;

  const VaultHomeScreen({
    super.key,
    required this.security,
    required this.db,
  });

  @override
  State<VaultHomeScreen> createState() => _VaultHomeScreenState();
}

class _VaultHomeScreenState extends State<VaultHomeScreen> {
  final OcrService _ocr = OcrService();
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _results = [];
  String _selectedCategory = 'All';
  bool _isProcessingScan = false;

  static const List<String> _categories = [
    'All',
    'IDs & Cards',
    'Receipts & Bills',
    'Auto & Maintenance',
    'School & Exams',
    'General',
  ];

  @override
  void initState() {
    super.initState();
    _runSearch('');
  }

  @override
  void dispose() {
    _ocr.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String query) async {
    final rows = await widget.db.searchDocuments(query);
    if (!mounted) return;
    setState(() {
      if (_selectedCategory == 'All') {
        _results = rows;
      } else {
        _results = rows.where((r) => r['category'] == _selectedCategory).toList();
      }
    });
  }

  Future<void> _captureAndSaveDocument(ImageSource source) async {
    final XFile? picked = await _picker.pickImage(
      source: source,
      imageQuality: 90,
    );
    if (picked == null) return;

    setState(() => _isProcessingScan = true);

    try {
      final extractedText = await _ocr.extractTextFromImage(picked.path);

      if (!mounted) return;
      final meta = await _showSaveMetadataDialog(extractedText);
      if (meta == null) {
        setState(() => _isProcessingScan = false);
        return;
      }

      final plainBytes = await File(picked.path).readAsBytes();
      final encryptedBytes = await widget.security.encryptBytes(plainBytes);

      final appDir = await getApplicationDocumentsDirectory();
      final vaultDir = Directory(p.join(appDir.path, 'encrypted_scans'));
      if (!await vaultDir.exists()) {
        await vaultDir.create(recursive: true);
      }

      final encFileName = 'scan_${DateTime.now().millisecondsSinceEpoch}.enc';
      final encFile = File(p.join(vaultDir.path, encFileName));
      await encFile.writeAsBytes(encryptedBytes);

      await File(picked.path).delete().catchError((_) => File(picked.path));

      await widget.db.insertDocument(
        title: meta['title']!,
        category: meta['category']!,
        encryptedFilePath: encFile.path,
        ocrText: extractedText,
        expiryDate: meta['expiryDate'],
      );

      await _runSearch(_searchController.text);
    } finally {
      if (mounted) setState(() => _isProcessingScan = false);
    }
  }

  Future<Map<String, String?>?> _showSaveMetadataDialog(String ocrPreview) async {
    final titleCtrl = TextEditingController();
    String chosenCategory = 'General';
    DateTime? selectedExpiry;

    return showDialog<Map<String, String?>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Save Encrypted Scan'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Document Title (e.g. Ghana Card, Brake Receipt)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: chosenCategory,
                      decoration: const InputDecoration(
                        labelText: 'Category',
                        border: OutlineInputBorder(),
                      ),
                      items: _categories
                          .where((c) => c != 'All')
                          .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) setDialogState(() => chosenCategory = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final pickedDate = await showDatePicker(
                          context: ctx,
                          initialDate: DateTime.now().add(const Duration(days: 30)),
                          firstDate: DateTime.now(),
                          lastDate: DateTime.now().add(const Duration(days: 3650)),
                        );
                        if (pickedDate != null) {
                          setDialogState(() => selectedExpiry = pickedDate);
                        }
                      },
                      icon: const Icon(Icons.event_available_outlined),
                      label: Text(
                        selectedExpiry == null
                            ? 'Optional: Set Expiry / Renewal Date'
                            : 'Expires: ${selectedExpiry!.toIso8601String().split('T').first}',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      ocrPreview.isEmpty
                          ? 'No printed text detected (still saved & encrypted).'
                          : 'Detected text preview:\n"${ocrPreview.replaceAll('\n', ' ').trim()}"',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, null),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    final title = titleCtrl.text.trim().isEmpty
                        ? 'Untitled Scan'
                        : titleCtrl.text.trim();
                    Navigator.pop(ctx, {
                      'title': title,
                      'category': chosenCategory,
                      'expiryDate': selectedExpiry?.toIso8601String().split('T').first,
                    });
                  },
                  child: const Text('Encrypt & Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pocket Vault'),
        actions: [
          IconButton(
            tooltip: 'Lock Vault',
            icon: const Icon(Icons.lock_outline),
            onPressed: () {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const VaultLockScreen()),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: _runSearch,
              decoration: InputDecoration(
                hintText: 'Search any word inside your scans...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          _runSearch('');
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: _categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final cat = _categories[index];
                final isSelected = cat == _selectedCategory;
                return FilterChip(
                  label: Text(cat),
                  selected: isSelected,
                  onSelected: (_) {
                    setState(() => _selectedCategory = cat);
                    _runSearch(_searchController.text);
                  },
                );
              },
            ),
          ),
          if (_isProcessingScan) const LinearProgressIndicator(),
          Expanded(
            child: _results.isEmpty
                ? const Center(
                    child: Text(
                      'No encrypted documents found.\nTap Scan below to add your first record.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white60),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _results.length,
                    itemBuilder: (context, index) {
                      final doc = _results[index];
                      final snippet = doc['match_snippet'] as String?;
                      final expiry = doc['expiry_date'] as String?;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: ListTile(
                          leading: const Icon(Icons.description_outlined, color: Colors.tealAccent),
                          title: Text(doc['title'] as String),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${doc['category']} • AES-256${expiry != null ? ' • Exp: $expiry' : ''}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              if (snippet != null && snippet.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    snippet,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.tealAccent,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () async {
                            final deleted = await Navigator.of(context).push<bool>(
                              MaterialPageRoute(
                                builder: (_) => DocumentDetailScreen(
                                  document: doc,
                                  security: widget.security,
                                  db: widget.db,
                                ),
                              ),
                            );
                            if (deleted == true) {
                              _runSearch(_searchController.text);
                            }
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton.extended(
            heroTag: 'gallery_btn',
            onPressed: _isProcessingScan
                ? null
                : () => _captureAndSaveDocument(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Import'),
          ),
          const SizedBox(width: 12),
          FloatingActionButton.extended(
            heroTag: 'camera_btn',
            onPressed: _isProcessingScan
                ? null
                : () => _captureAndSaveDocument(ImageSource.camera),
            icon: const Icon(Icons.document_scanner_outlined),
            label: const Text('Scan'),
          ),
        ],
      ),
    );
  }
}

class DocumentDetailScreen extends StatefulWidget {
  final Map<String, dynamic> document;
  final VaultSecurityService security;
  final VaultDbService db;

  const DocumentDetailScreen({
    super.key,
    required this.document,
    required this.security,
    required this.db,
  });

  @override
  State<DocumentDetailScreen> createState() => _DocumentDetailScreenState();
}

class _DocumentDetailScreenState extends State<DocumentDetailScreen> {
  final PdfExportService _pdfExport = PdfExportService();
  Uint8List? _decryptedBytes;
  String? _ocrText;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _loadDocumentDetails();
  }

  Future<void> _loadDocumentDetails() async {
    final encFile = File(widget.document['encrypted_file_path'] as String);
    if (await encFile.exists()) {
      final cipherBytes = await encFile.readAsBytes();
      final plainBytes = await widget.security.decryptBytes(cipherBytes);
      if (mounted) setState(() => _decryptedBytes = plainBytes);
    }
    final text = await widget.db.getOcrText(widget.document['id'] as int);
    if (mounted) setState(() => _ocrText = text);
  }

  Future<void> _deleteDocument() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Encrypted Scan?'),
        content: const Text('This permanently erases the encrypted file and search index.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final encFile = File(widget.document['encrypted_file_path'] as String);
    if (await encFile.exists()) await encFile.delete();
    await widget.db.deleteDocument(widget.document['id'] as int);
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _promptWatermarkAndShare() async {
    if (_decryptedBytes == null) return;
    final today = DateTime.now().toIso8601String().split('T').first;
    final watermarkCtrl = TextEditingController(
      text: 'FOR VERIFICATION ONLY - $today',
    );
    bool includeWatermark = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Share Clean PDF'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Stamp Security Watermark'),
                    value: includeWatermark,
                    onChanged: (val) => setDialogState(() => includeWatermark = val),
                  ),
                  if (includeWatermark)
                    TextField(
                      controller: watermarkCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Watermark Text',
                        border: OutlineInputBorder(),
                      ),
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.share),
                  label: const Text('Share PDF'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _isExporting = true);
    try {
      await _pdfExport.shareAsWatermarkedPdf(
        decryptedImageBytes: _decryptedBytes!,
        documentTitle: widget.document['title'] as String,
        watermarkText: includeWatermark ? watermarkCtrl.text : null,
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.document['title'] as String),
        actions: [
          if (_ocrText != null && _ocrText!.trim().isNotEmpty)
            IconButton(
              tooltip: 'Copy Extracted Text',
              icon: const Icon(Icons.copy_all_outlined),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: _ocrText!));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Extracted OCR text copied to clipboard')),
                );
              },
            ),
          IconButton(
            tooltip: 'Delete Scan',
            icon: const Icon(Icons.delete_outline),
            onPressed: _deleteDocument,
          ),
        ],
      ),
      body: _decryptedBytes == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(
                  child: InteractiveViewer(
                    child: Center(
                      child: Image.memory(_decryptedBytes!),
                    ),
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  color: Colors.black26,
                  child: FilledButton.icon(
                    onPressed: _isExporting ? null : _promptWatermarkAndShare,
                    icon: const Icon(Icons.verified_user_outlined),
                    label: Text(
                      _isExporting
                          ? 'Generating Watermarked PDF...'
                          : 'Share as Watermarked PDF',
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
