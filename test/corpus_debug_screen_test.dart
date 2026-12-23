import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:vita_app/screens/debug/corpus_debug_screen.dart';
import 'package:vita_app/services/corpus_service.dart';

void main() {
  late Directory dir;
  late Map<String, List<int>> bucket;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('vita_debug_test_');
    bucket = {};
    final glosas = <String, List<Map<String, dynamic>>>{};
    for (final n in ['BANCO', 'BANCO_VAR02', 'MAS']) {
      final gz = gzip.encode(utf8.encode('{"metadata":{"glosa":"$n"}}'));
      bucket['$n.json.gz'] = gz;
      (glosas[IndiceCorpus.claveBase(n)] ??= []).add({
        'f': '$n.json.gz',
        'h': sha256.convert(gz).toString().substring(0, 16),
        'b': gz.length,
      });
    }
    bucket[CorpusService.nombreIndice] =
        gzip.encode(utf8.encode(jsonEncode({'formato': 1, 'glosas': glosas})));
  });

  tearDown(() => dir.deleteSync(recursive: true));

  CorpusService corpus() => CorpusService(
        client: MockClient((r) async {
          final b = bucket[r.url.pathSegments.last];
          return b == null
              ? http.Response('', 404)
              : http.Response.bytes(b, 200);
        }),
        urlBase: Uri.parse('https://falso.test/bucket-de-prueba/'),
        directorio: () async => dir,
      );

  /// La pantalla hace E/S real (disco, Isolate.run): hay que dejarla correr
  /// fuera del reloj falso hasta que aparezca [texto]. El margen es amplio
  /// porque la suite completa corre varios archivos a la vez.
  Future<void> esperar(WidgetTester tester, String texto) async {
    for (var i = 0; i < 300; i++) {
      await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      // Espera también a que la pantalla quede libre: mientras está
      // ocupada los botones no responden.
      if (find.textContaining(texto).evaluate().isNotEmpty &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty) {
        return;
      }
    }
    fail('No apareció "$texto" con la pantalla libre');
  }

  List<String> lineas(WidgetTester tester) => tester
      .widgetList<SelectableText>(find.byType(SelectableText))
      .map((w) => w.data!)
      .toList();

  testWidgets('mide índice, descarga y gunzip; la segunda vez, de caché',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: CorpusDebugScreen(
            corpus: corpus(), tipoRed: () async => 'wifi')));
    await tester.tap(find.text('Glosas CSV'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'BANCO,LETRA:A,NOEXISTE,MAS');

    await tester.tap(find.text('Descargar'));
    await esperar(tester, 'TOTAL');

    var log = lineas(tester);
    expect(log, contains(startsWith('indice ')));
    expect(log,
        contains(allOf(startsWith('plan 3 archivos'), contains('NOEXISTE'))));
    expect(log, contains(allOf(startsWith('descarga '), contains('miss=3'))));
    expect(log.where((l) => l.startsWith('  gunzip ')), hasLength(3));
    expect(log, contains(startsWith('gunzip ')));

    await tester.tap(find.text('Descargar'));
    await esperar(tester, 'hit=3');
    log = lineas(tester);
    expect(log.where((l) => l.trim().startsWith('HIT')), hasLength(3));

    // Una línea RESUMEN por ejecución, siempre la última de cada una.
    final resumenes = log.where((l) => l.startsWith('RESUMEN ')).toList();
    expect(resumenes, hasLength(2));
    expect(log.last, resumenes.last);
    expect(resumenes[0], allOf(contains('red=wifi'), contains('cache=frío'),
        contains('archivos=3'), contains('indice_origen=red'),
        contains('fallos=0')));
    expect(resumenes[1], allOf(contains('cache=caliente'),
        contains('indice_origen=memoria')));

    // "Copiar tabla" deja una tabla markdown con cabecera y una fila por
    // ejecución.
    String? copiado;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copiado = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    await tester.tap(find.text('Copiar tabla (2)'));
    await tester.pump();

    final filas = copiado!.split('\n');
    expect(filas, hasLength(4));
    expect(filas[0], startsWith('| frase | red | caché'));
    expect(filas[2], startsWith('| BANCO,LETRA:A,NOEXISTE,MAS | wifi | frío | 3 |'));
    expect(filas[3], contains('| caliente |'));
  });

  testWidgets('un error se muestra en el registro', (tester) async {
    bucket.remove(CorpusService.nombreIndice);
    await tester.pumpWidget(MaterialApp(home: CorpusDebugScreen(corpus: corpus())));

    await tester.tap(find.text('Revalidar índice'));
    await esperar(tester, 'ERROR');

    expect(lineas(tester), contains(contains('no está en el corpus')));
  });
}
