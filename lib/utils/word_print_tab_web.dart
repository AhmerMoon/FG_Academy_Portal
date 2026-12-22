import 'dart:js_interop';

@JS('academyOpenWordPrintTab')
external JSString? _openTab();

@JS('academyNavigateWordPrintTab')
external void _navigateTab(JSString token, JSString url);

String? openWordPrintTab() => _openTab()?.toDart;
void navigateWordPrintTab(String token, Uri url) =>
    _navigateTab(token.toJS, url.toString().toJS);
