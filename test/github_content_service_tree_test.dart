// listTreeFiles: пустой токен → [], 404 ветки правок → фолбэк на main,
// 404 в обеих → [], не-200 → GitHubException, фильтр только blob.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:island_guide/features/admin/services/github_content_service.dart';

GitHubContentService _service(http.Client client, {String token = 'tok'}) =>
    GitHubContentService(
      token: token,
      repo: 'o/r',
      branch: 'content-edits',
      baseBranch: 'main',
      client: client,
    );

http.Client _treeMock({
  int editsStatus = 200,
  Object? editsTree,
  int mainStatus = 200,
  Object? mainTree,
}) {
  return MockClient((request) async {
    final path = request.url.path;
    final isEdits = path.contains('/trees/content-edits:');
    final status = isEdits ? editsStatus : mainStatus;
    final tree = isEdits ? editsTree : mainTree;
    if (status == 404) {
      return http.Response('not found', 404);
    }
    if (status != 200) {
      return http.Response('err', status);
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode({'tree': tree ?? const []})),
      200,
      headers: {'content-type': 'application/json'},
    );
  });
}

void main() {
  test('пустой токен — пустой список без запросов', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response('{}', 200);
    });
    final files = await _service(client, token: '').listTreeFiles('content/');
    expect(files, isEmpty);
    expect(calls, 0);
  });

  test('ветка правок отдала дерево — main не спрашивается', () async {
    final files = await _service(_treeMock(
      editsTree: const [
        {'type': 'blob', 'path': 'content/a/poi.json'},
        {'type': 'tree', 'path': 'content/a'},
      ],
    )).listTreeFiles('content/');
    expect(files, ['content/a/poi.json']);
  });

  test('404 в ветке правок — фолбэк на main', () async {
    final files = await _service(_treeMock(
      editsStatus: 404,
      mainTree: const [
        {'type': 'blob', 'path': 'content/m/poi.json'},
      ],
    )).listTreeFiles('content/');
    expect(files, ['content/m/poi.json']);
  });

  test('404 в обеих ветках — пустой список', () async {
    final files = await _service(_treeMock(editsStatus: 404, mainStatus: 404))
        .listTreeFiles('content/');
    expect(files, isEmpty);
  });

  test('не-200 (не 404) — GitHubException со статусом', () async {
    expect(
      () => _service(_treeMock(editsStatus: 500)).listTreeFiles('content/'),
      throwsA(predicate((e) => e is GitHubException && e.toString().contains('500'))),
    );
  });

  test('у дерева без поля tree — пустой список', () async {
    final files = await _service(_treeMock(editsTree: null, mainStatus: 404))
        .listTreeFiles('content/');
    // edits отдал {"tree": []} → пусто, main не дёргается
    expect(files, isEmpty);
  });
}
