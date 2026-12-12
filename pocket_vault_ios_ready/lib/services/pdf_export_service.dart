import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

class PdfExportService {
  Future<void> shareAsWatermarkedPdf({
    required Uint8List decryptedImageBytes,
    required String documentTitle,
    String? watermarkText,
  }) async {
    final pdf = pw.Document();
    final image = pw.MemoryImage(decryptedImageBytes);

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context context) {
          return pw.Stack(
            alignment: pw.Alignment.center,
            children: [
              pw.Center(
                child: pw.Image(image, fit: pw.BoxFit.contain),
              ),
              if (watermarkText != null && watermarkText.trim().isNotEmpty)
                pw.Transform.rotate(
                  angle: -math.pi / 5,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(
                        color: const PdfColor(0.8, 0.1, 0.1, 0.35),
                        width: 2,
                      ),
                    ),
                    child: pw.Text(
                      watermarkText.toUpperCase(),
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(
                        fontSize: 24,
                        fontWeight: pw.FontWeight.bold,
                        color: const PdfColor(0.8, 0.1, 0.1, 0.35),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );

    final tempDir = await getTemporaryDirectory();
    final safeName = documentTitle.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final tempPdfFile = File(p.join(tempDir.path, '$safeName.pdf'));
    await tempPdfFile.writeAsBytes(await pdf.save());

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(tempPdfFile.path)],
        title: documentTitle,
      ),
    );
  }
}
