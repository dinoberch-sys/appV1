// Анхны Dart програм.
//
// Ажиллуулах:   VS Code-ийн Terminal (⌃`) дээр
//     dart run bin/hello.dart
//
// Compile хийж, тусдаа програм болгох:
//     dart compile exe bin/hello.dart -o hello
//     ./hello

void main() {
  String ner = 'Сурагч'; // ← өөрийн нэрээ бич
  int nas = 15;

  print('Сайн уу, $ner!');
  print('Чи $nas настай, 10 жилийн дараа ${nas + 10} настай болно.');

  // Давталт
  for (int i = 1; i <= 5; i++) {
    print('$i x 7 = ${i * 7}');
  }

  // Жагсаалт
  List<String> hel = ['Dart', 'Flutter', 'HTML'];
  for (final h in hel) {
    print('Би $h сурна');
  }
}
