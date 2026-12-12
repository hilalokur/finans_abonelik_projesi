import 'package:flutter/material.dart' as m;
import 'package:flutter/widgets.dart';

import 'app_language.dart';

/// Flutter'ın Text bileşeninin seçili dile çeviren sürümü.
/// Ekranlarda `import 'package:flutter/material.dart' hide Text;` ile birlikte
/// kullanılır; böylece mevcut `Text('...')` ve `const Text('...')` kodları
/// değişmeden çevrilir. Kayıtlı veriler değişmez, yalnızca gösterilen metin.
class Text extends StatelessWidget {
  const Text(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
  });

  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) {
    LanguageScope.of(context); // dil değişince yeniden çiz
    return m.Text(
      tr(data),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
    );
  }
}
