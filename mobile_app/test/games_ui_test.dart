import 'package:cognitive_care/games/engine/game_types.dart';
import 'package:cognitive_care/games/engine/quiz.dart';
import 'package:cognitive_care/games/ui/quiz_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

QuizGame twoQuestions() => QuizGame(
      code: 'x',
      difficulty: 1,
      questions: const <Question>[
        Question(prompt: 'q1', options: <String>['a', 'b', 'c'], correctIndex: 1),
        Question(prompt: 'q2', options: <String>['a', 'b', 'c'], correctIndex: 0),
      ],
    );

void main() {
  testWidgets('answering every question finishes the game with the right result', (WidgetTester tester) async {
    GameResultData? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: QuizView(game: twoQuestions(), onFinished: (GameResultData r) => result = r, onQuit: () {})),
    ));
    expect(find.text('Question 1 of 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('option-1')));
    await tester.pump();
    expect(find.text('Question 2 of 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('option-0')));
    await tester.pump();
    expect(result, isNotNull);
    expect(result!.accuracy, 1.0);
    expect(result!.completed, isTrue);
    await tester.pumpWidget(const SizedBox()); // dispose the view and its timer
  });

  testWidgets('the hint button disables one wrong option', (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: QuizView(game: twoQuestions(), onFinished: (GameResultData r) {}, onQuit: () {})),
    ));
    await tester.tap(find.text('Hint'));
    await tester.pump();
    // correct answer is option 1; the first wrong option (0) is hidden
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('option-0'))).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('option-1'))).onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });
}
