# jarrlyyui_language

A standalone, pure-Dart tokenizer, parser and validator for the version 1 `.jui` declarative UI language. It has no Flutter dependency and is imported by GTN2's package runtime.

The Flutter host renders the validated syntax tree using native widgets in `lib/core/packages/jui_screen_renderer.dart`. This package remains responsible only for parsing and semantic validation; it does not render widgets, resolve host bindings, execute expressions or dispatch actions.

## Example

~~~jui
screen "game.home" version 1 {
  column id "root" gap 16 {
    text key "home.title" style "headline"
    input id "guess.input" bind "guess.text" type integer
    button id "guess.submit" key "guess.submit" action "game.submitGuess"
  }
}
~~~

## Usage

~~~dart
import 'package:jarrlyyui_language/jarrlyyui_language.dart';

final result = JuiParser().parse(source);
if (!result.isSuccess) {
  for (final diagnostic in result.diagnostics) {
    print(diagnostic);
  }
  return;
}

final document = result.document!;
~~~

The parser returns an immutable syntax tree only when syntax and local semantic checks pass. The Flutter host resolves the bounded bindings and renders the tree. It does not evaluate arbitrary expressions or load remote executable UI code.

## v1 boundaries

- Block-based syntax with no embedded expressions or code execution.
- Stable source spans and diagnostic codes.
- Bounded source length, nesting depth and node count.
- Unique IDs and node-specific attribute contracts.
- Host bindings and actions are validated later by the Flutter host.
- No WebView, JavaScript engine, filesystem access or network access.

Run the package tests with:

~~~sh
dart pub get
dart analyze
dart test
~~~

The package-specific workflow runs independently from GTN2's Android and Windows application builds.
