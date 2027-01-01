import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:pauselock_app/src/services/auth_service.dart';
import 'package:pauselock_app/src/theme/app_theme.dart';

class CuratedBuildsEditor extends StatefulWidget {
  const CuratedBuildsEditor({super.key});

  @override
  State<CuratedBuildsEditor> createState() => _CuratedBuildsEditorState();
}

class _CuratedBuildsEditorState extends State<CuratedBuildsEditor> {
  final _controller = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _message;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final document = await AuthService.getCuratedBuildDocument();
      if (!mounted) return;
      setState(() {
        _controller.text = const JsonEncoder.withIndent('  ').convert(document);
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = '$error'.replaceFirst('FormatException: ', '');
          _error = true;
          _loading = false;
        });
      }
    }
  }

  Map<String, dynamic>? _parse() {
    try {
      final document = jsonDecode(_controller.text) as Map<String, dynamic>;
      if (document.isEmpty) {
        throw const FormatException(
            'The catalog must be a non-empty JSON object.');
      }
      return document;
    } on FormatException catch (error) {
      setState(() {
        _message = 'Invalid JSON: ${error.message}';
        _error = true;
      });
      return null;
    }
  }

  void _format() {
    final document = _parse();
    if (document == null) return;
    setState(() {
      _controller.text = const JsonEncoder.withIndent('  ').convert(document);
      _message = 'JSON formatted. Server validation runs when you save.';
      _error = false;
    });
  }

  Future<void> _save() async {
    final document = _parse();
    if (document == null) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final result = await AuthService.saveCuratedBuildDocument(document);
      if (!mounted) return;
      setState(() {
        _controller.text = const JsonEncoder.withIndent('  ').convert(result);
        _message =
            'Curated build catalog saved and published on this environment.';
        _error = false;
        _saving = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = '$error'.replaceFirst('FormatException: ', '');
          _error = true;
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
          child: CircularProgressIndicator(color: AppTheme.primaryColor));
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Curated Hero Builds',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 10),
          const Text(
            'Edit the complete JSON catalog: one guide per hero, early/mid/late phases, situational items, four abilities, and a 16-level skill order. '
            'Changes apply only to this environment. Save keeps the current text if the server rejects it.',
            style: TextStyle(color: AppTheme.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save, size: 17),
                label: Text(_saving ? 'Saving…' : 'Validate & save'),
              ),
              OutlinedButton.icon(
                onPressed: _saving ? null : _format,
                icon: const Icon(Icons.data_object, size: 17),
                label: const Text('Format JSON'),
              ),
              OutlinedButton.icon(
                onPressed: _saving ? null : _load,
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Discard & reload'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _message!,
                style: TextStyle(
                    color:
                        _error ? AppTheme.errorColor : AppTheme.successColor),
              ),
            ),
          TextField(
            controller: _controller,
            minLines: 28,
            maxLines: 55,
            style: const TextStyle(
                fontFamily: 'monospace', fontSize: 12, height: 1.4),
            decoration: const InputDecoration(
              alignLabelWithHint: true,
              labelText: 'curated_builds.json',
            ),
          ),
        ],
      ),
    );
  }
}
