import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local-only inspiration and engagement experience for BARBERLY customers.
/// No Firebase reads/writes, account identifiers, or network image requests.
class BarberlyEngagementHub extends StatefulWidget {
  const BarberlyEngagementHub({super.key});

  @override
  State<BarberlyEngagementHub> createState() => _BarberlyEngagementHubState();
}

class _BarberlyEngagementHubState extends State<BarberlyEngagementHub> {
  static const _favoritesKey = 'barberly_style_favorites_v1';
  static const _quizDoneKey = 'barberly_style_quiz_done_v1';
  static const _tipsReadKey = 'barberly_tips_read_v1';
  static const _hairTypeKey = 'barberly_quiz_hair_type_v1';
  static const _lookKey = 'barberly_quiz_look_v1';

  final Set<String> _favorites = {};
  final Set<String> _readTips = {};
  bool _quizDone = false;
  bool _loaded = false;
  String _hairType = 'متموّج';
  String _look = 'مرتب وكلاسيكي';
  String _category = 'الكل';

  static const _styles = <_HaircutStyle>[
    _HaircutStyle('fade', 'Low Fade', 'تدرّج منخفض وأنيق', 'Fade', 'متموّج', 'مرتب وكلاسيكي', Icons.content_cut_rounded),
    _HaircutStyle('mid_fade', 'Mid Fade', 'تدرّج متوسط ومتوازن', 'Fade', 'مستقيم', 'عصري وجريء', Icons.bolt_rounded),
    _HaircutStyle('taper', 'Taper', 'تدرّج ناعم حول الرقبة', 'Taper', 'متموّج', 'مرتب وكلاسيكي', Icons.auto_awesome_rounded),
    _HaircutStyle('classic', 'Classic Side Part', 'فرق جانبي بمظهر راقٍ', 'Classic', 'مستقيم', 'مرتب وكلاسيكي', Icons.person_rounded),
    _HaircutStyle('buzz', 'Buzz Cut', 'قَصّة قصيرة وعملية', 'Short', 'مجعد', 'بسيط وعملي', Icons.flash_on_rounded),
    _HaircutStyle('curly', 'Curly Top', 'حافظ على تجاعيد شعرك', 'Curly', 'مجعد', 'عصري وجريء', Icons.waves_rounded),
    _HaircutStyle('crop', 'Textured Crop', 'ملمس طبيعي مع جوانب قصيرة', 'Modern', 'متموّج', 'عصري وجريء', Icons.layers_rounded),
    _HaircutStyle('slick', 'Slick Back', 'تصفيف للخلف بإطلالة كلاسيكية', 'Classic', 'مستقيم', 'مرتب وكلاسيكي', Icons.trending_up_rounded),
  ];

  static const _tips = <_CareTip>[
    _CareTip('wash', 'اغسل شعرك باعتدال', 'اختر شامبو مناسباً لنوع شعرك، وتجنّب الإفراط في الغسل حتى لا تجف فروة الرأس.', Icons.water_drop_rounded),
    _CareTip('trim', 'حافظ على تحديد القَصّة', 'زيارة الحلاق بانتظام تساعد على بقاء التدرّج والحواف مرتّبة.', Icons.content_cut_rounded),
    _CareTip('dry', 'جفّف بلطف', 'استعمل منشفة ناعمة بالتربيت بدلاً من فرك الشعر بقوة.', Icons.air_rounded),
    _CareTip('product', 'لا تكثر من المنتجات', 'ابدأ بكمية صغيرة من منتج التصفيف، ثم زدها عند الحاجة.', Icons.spa_rounded),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_loadLocalState());
  }

  Future<void> _loadLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _favorites.addAll(prefs.getStringList(_favoritesKey) ?? const []);
        _readTips.addAll(prefs.getStringList(_tipsReadKey) ?? const []);
        _quizDone = prefs.getBool(_quizDoneKey) ?? false;
        _hairType = prefs.getString(_hairTypeKey) ?? _hairType;
        _look = prefs.getString(_lookKey) ?? _look;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _saveLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_favoritesKey, _favorites.toList()..sort());
      await prefs.setStringList(_tipsReadKey, _readTips.toList()..sort());
      await prefs.setBool(_quizDoneKey, _quizDone);
      await prefs.setString(_hairTypeKey, _hairType);
      await prefs.setString(_lookKey, _look);
    } catch (_) {
      // The feature remains usable for this session if local storage is unavailable.
    }
  }

  void _toggleFavorite(String id) {
    setState(() {
      if (!_favorites.add(id)) _favorites.remove(id);
    });
    unawaited(_saveLocalState());
  }

  void _markTipRead(String id) {
    setState(() => _readTips.add(id));
    unawaited(_saveLocalState());
  }

  List<_HaircutStyle> get _recommendations {
    final exact = _styles
        .where((style) => style.hairType == _hairType && style.look == _look)
        .toList();
    if (exact.isNotEmpty) return exact;

    // When no exact combination exists, prioritize matching hair texture
    // rather than showing an empty recommendation panel.
    final matchingHair = _styles
        .where((style) => style.hairType == _hairType)
        .toList();
    if (matchingHair.isNotEmpty) return matchingHair.take(3).toList();

    final matchingLook = _styles
        .where((style) => style.look == _look)
        .toList();
    return matchingLook.take(3).toList();
  }

  List<_HaircutStyle> get _visibleStyles {
    if (_category == 'المفضلة') {
      return _styles
          .where((style) => _favorites.contains(style.id))
          .toList();
    }
    if (_category == 'الكل') return _styles;
    return _styles
        .where((style) => style.category == _category)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('اكتشف ستايلك'),
          actions: [
            IconButton(
              tooltip: 'المفضلة',
              onPressed: () => setState(() => _category = 'المفضلة'),
              icon: const Icon(Icons.favorite_rounded),
            ),
          ],
        ),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  _hero(context),
                  const SizedBox(height: 14),
                  _dailySpotlight(context),
                  const SizedBox(height: 22),
                  _sectionTitle(context, 'اختَر القَصّة التي تشبهك', 'إلهام جديد قبل زيارتك القادمة'),
                  const SizedBox(height: 12),
                  _categoryFilters(context),
                  const SizedBox(height: 12),
                  if (_visibleStyles.isEmpty)
                    _emptyFavorites(context)
                  else
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _visibleStyles.length,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: .83,
                      ),
                      itemBuilder: (context, index) => _styleCard(context, _visibleStyles[index]),
                    ),
                  const SizedBox(height: 26),
                  _sectionTitle(context, 'مستشار الستايل', 'ثلاث اختيارات بسيطة لاقتراح قَصّة مناسبة'),
                  const SizedBox(height: 12),
                  _quizCard(context),
                  const SizedBox(height: 26),
                  _sectionTitle(context, 'إنجازاتك', 'شارات مرتبطة بنشاطك داخل هذا الهاتف'),
                  const SizedBox(height: 12),
                  _badges(context),
                  const SizedBox(height: 26),
                  _sectionTitle(context, 'نصائح الحلاق', 'معلومات قصيرة للعناية بمظهرك'),
                  const SizedBox(height: 12),
                  ..._tips.map((tip) => _tipCard(context, tip)),
                  const SizedBox(height: 16),
                  Text(
                    'تُحفظ المفضلة والإنجازات على جهازك فقط. لا تُرسل هذه الاختيارات إلى BARBERLY أو Firebase.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _dailySpotlight(BuildContext context) {
    final day = DateTime.now().difference(DateTime(2025, 1, 1)).inDays;
    final style = _styles[day.abs() % _styles.length];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF31251B), Color(0xFF151517)],
        ),
        border: Border.all(color: const Color(0xFFFFB547).withValues(alpha: .5)),
      ),
      child: Row(children: [
        SizedBox(
          width: 92,
          height: 92,
          child: CustomPaint(painter: _HaircutArtwork(styleId: style.id)),
        ),
        const SizedBox(width: 14),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('اختيار اليوم',
              style: TextStyle(color:Color(0xFFFFC66D),fontWeight:FontWeight.w900,fontSize:11)),
            const SizedBox(height:5),
            Text(style.name,
              style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w900,fontSize:17)),
            const SizedBox(height:4),
            Text(style.description,
              style:const TextStyle(color:Color(0xFFD4C9B8),fontSize:11,height:1.4)),
            const SizedBox(height:9),
            Align(
              alignment:AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed:()=>setState(()=>_category=style.category),
                icon:const Icon(Icons.auto_awesome_rounded,size:16),
                label:const Text('اكتشف القصّة'),
                style:TextButton.styleFrom(foregroundColor:const Color(0xFFFFC66D),padding:EdgeInsets.zero),
              ),
            ),
          ],
        )),
      ]),
    );
  }

  Widget _hero(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF28201A), Color(0xFF111113), Color(0xFF080809)],
        ),
        border: Border.all(color: const Color(0xFFFFB547).withValues(alpha: .45)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('YOUR LOOK. YOUR RULES.',
                    style: TextStyle(color: Color(0xFFFFC66D), fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.3)),
                const SizedBox(height: 10),
                const Text('ستايلك يبدأ\nمن اختيارك',
                    style: TextStyle(color: Colors.white, fontSize: 25, height: 1.25, fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                Text('اكتشف أفكاراً جديدة واحتفظ بما يعجبك.',
                    style: TextStyle(color: Colors.white.withValues(alpha: .75), height: 1.5, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFFFFB547).withValues(alpha: .13),
              border: Border.all(color: const Color(0xFFFFB547).withValues(alpha: .6), width: 1.5),
            ),
            child: const Icon(Icons.content_cut_rounded, color: Color(0xFFFFC66D), size: 36),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title, String subtitle) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
        const SizedBox(height: 3),
        Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      ]);

  Widget _categoryFilters(BuildContext context) {
    const categories = ['الكل', 'Fade', 'Taper', 'Classic', 'Short', 'Curly', 'Modern', 'المفضلة'];
    return SizedBox(
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 7),
        itemBuilder: (context, index) {
          final value = categories[index];
          final selected = value == _category;
          return ChoiceChip(
            label: Text(value),
            selected: selected,
            onSelected: (_) => setState(() => _category = value),
            selectedColor: const Color(0xFFFFB547).withValues(alpha: .2),
            side: BorderSide(color: selected ? const Color(0xFFFFB547) : Theme.of(context).colorScheme.outlineVariant),
            labelStyle: TextStyle(fontWeight: FontWeight.w800, color: selected ? const Color(0xFFFFB547) : null),
          );
        },
      ),
    );
  }

  Widget _styleCard(BuildContext context, _HaircutStyle style) {
    final favorite = _favorites.contains(style.id);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                  colors: [Color(0xFF38302A), Color(0xFF171719)]),
              ),
              child: Stack(
                children: [
                  Positioned(right: 12, top: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .35), borderRadius: BorderRadius.circular(20)),
                      child: Text(style.category, style: const TextStyle(color: Color(0xFFFFC66D), fontSize: 10, fontWeight: FontWeight.w800)),
                    )),
                  CustomPaint(
                    size: const Size(180, 150),
                    painter: _HaircutArtwork(styleId: style.id),
                  ),
                  Positioned(left: 8, top: 8,
                    child: IconButton.filledTonal(
                      tooltip: favorite ? 'إزالة من المفضلة' : 'أضف إلى المفضلة',
                      onPressed: () => _toggleFavorite(style.id),
                      icon: Icon(favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded),
                    )),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 11),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(style.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                ),
                const SizedBox(width: 4),
                Icon(style.icon, size: 15, color: Theme.of(context).colorScheme.secondary),
              ]),
              const SizedBox(height: 3),
              Text(style.description, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11)),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _emptyFavorites(BuildContext context) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
    child: const Column(children: [
      Icon(Icons.favorite_border_rounded, size: 34, color: Color(0xFFFFB547)),
      SizedBox(height: 8),
      Text('لم تحفظ أي قَصّة بعد', style: TextStyle(fontWeight: FontWeight.w900)),
      SizedBox(height: 4),
      Text('اضغط على القلب في أي بطاقة لإضافتها إلى المفضلة.', textAlign: TextAlign.center),
    ]),
  );

  Widget _quizCard(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('ما طبيعة شعرك؟', style: TextStyle(fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Wrap(spacing: 7, children: ['مستقيم', 'متموّج', 'مجعد'].map((v) =>
          ChoiceChip(label: Text(v), selected: _hairType == v, onSelected: (_) => setState(() => _hairType = v))).toList()),
        const SizedBox(height: 12),
        const Text('ما الإطلالة التي تفضّلها؟', style: TextStyle(fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Wrap(spacing: 7, runSpacing: 5, children: ['مرتب وكلاسيكي', 'عصري وجريء', 'بسيط وعملي'].map((v) =>
          ChoiceChip(label: Text(v), selected: _look == v, onSelected: (_) => setState(() => _look = v))).toList()),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () {
            setState(() => _quizDone = true);
            unawaited(_saveLocalState());
          },
          icon: const Icon(Icons.auto_awesome_rounded),
          label: const Text('اعرض اقتراحاتي'),
        ),
        if (_quizDone) ...[
          const SizedBox(height: 12),
          Text(_recommendations.isEmpty ? 'جرّب اختياراً آخر لنجد قَصّة مناسبة.' : 'اقتراحات أولية — ناقشها مع حلاقك قبل الاختيار.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          ..._recommendations.map((style) => ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(backgroundColor: Color(0x22FFB547), child: Icon(Icons.content_cut_rounded, color: Color(0xFFFFB547))),
            title: Text(style.name, style: const TextStyle(fontWeight: FontWeight.w900)),
            subtitle: Text(style.description),
            trailing: IconButton(onPressed: () => _toggleFavorite(style.id), icon: Icon(_favorites.contains(style.id) ? Icons.favorite : Icons.favorite_border)),
          )),
        ],
      ]),
    ),
  );

  Widget _badges(BuildContext context) {
    final badges = <(String, String, IconData, bool)>[
      ('أول إعجاب', 'حفظت أول قَصّة في المفضلة', Icons.favorite_rounded, _favorites.isNotEmpty),
      ('جامع القصّات', 'حفظت ثلاث قصّات أو أكثر', Icons.collections_rounded, _favorites.length >= 3),
      ('مكتشف الستايل', 'أكملت مستشار الستايل', Icons.auto_awesome_rounded, _quizDone),
      ('محب العناية', 'قرأت ثلاث نصائح أو أكثر', Icons.spa_rounded, _readTips.length >= 3),
    ];
    return Wrap(spacing: 9, runSpacing: 9, children: badges.map((badge) =>
      Container(
        width: (MediaQuery.sizeOf(context).width - 41) / 2,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: badge.$4 ? const Color(0x22FFB547) : Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: .35),
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: badge.$4 ? const Color(0x66FFB547) : Theme.of(context).colorScheme.outlineVariant),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(badge.$3, color: badge.$4 ? const Color(0xFFFFB547) : Theme.of(context).colorScheme.onSurfaceVariant, size: 25),
          const SizedBox(height: 8),
          Text(badge.$1, style: const TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 3),
          Text(badge.$2, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10)),
          const SizedBox(height: 6),
          Text(badge.$4 ? 'تم فتحها' : 'لم تُفتح بعد', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: badge.$4 ? const Color(0xFFFFB547) : null)),
        ]),
      )).toList());
  }

  Widget _tipCard(BuildContext context, _CareTip tip) {
    final read = _readTips.contains(tip.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        leading: CircleAvatar(backgroundColor: const Color(0x22FFB547), child: Icon(tip.icon, color: const Color(0xFFFFB547))),
        title: Text(tip.title, style: const TextStyle(fontWeight: FontWeight.w900)),
        subtitle: Text(read ? 'تمت القراءة' : 'اضغط لقراءة النصيحة', style: Theme.of(context).textTheme.bodySmall),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: [
          Text(tip.body, style: Theme.of(context).textTheme.bodyMedium),
          Align(alignment: Alignment.centerLeft, child: TextButton(
            onPressed: () => _markTipRead(tip.id),
            child: Text(read ? 'تمت إضافتها إلى إنجازاتك' : 'علّمني أنني قرأتها'),
          )),
        ],
      ),
    );
  }
}

class _HaircutStyle {
  const _HaircutStyle(this.id, this.name, this.description, this.category, this.hairType, this.look, this.icon);
  final String id, name, description, category, hairType, look;
  final IconData icon;
}

class _CareTip {
  const _CareTip(this.id, this.title, this.body, this.icon);
  final String id, title, body;
  final IconData icon;
}

/// Original vector portrait artwork; stays crisp and works fully offline.
class _HaircutArtwork extends CustomPainter {
  const _HaircutArtwork({required this.styleId});

  final String styleId;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 180, size.height / 180).clamp(0.1, 2.0).toDouble();
    canvas.save();
    canvas.translate((size.width - 180 * scale) / 2, (size.height - 180 * scale) / 2);
    canvas.scale(scale);
    final skin = Paint()..color = const Color(0xFFD8A17D);
    final skinShade = Paint()..color = const Color(0xFFB97959);
    final hair = Paint()..color = const Color(0xFF211A18);
    final hairLight = Paint()..color = const Color(0xFF443027);
    final shirt = Paint()..color = const Color(0xFFB77C3B);
    final line = Paint()
      ..color = const Color(0xFF171313)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // Neck and shoulders.
    final shoulders = Path()
      ..moveTo(20, 151)
      ..quadraticBezierTo(31, 132, 65, 129)
      ..lineTo(115, 129)
      ..quadraticBezierTo(151, 134, 161, 151)
      ..lineTo(161, 180)
      ..lineTo(20, 180)
      ..close();
    canvas.drawPath(shoulders, shirt);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(76, 119, 28, 39), const Radius.circular(10)),
      skinShade,
    );
    final collar = Path()
      ..moveTo(64, 140)
      ..lineTo(89, 160)
      ..lineTo(116, 140)
      ..lineTo(107, 132)
      ..lineTo(73, 132)
      ..close();
    canvas.drawPath(collar, Paint()..color = const Color(0xFF242020));

    // Ears and face.
    canvas.drawOval(const Rect.fromLTWH(42, 75, 18, 34), skinShade);
    canvas.drawOval(const Rect.fromLTWH(120, 75, 18, 34), skinShade);
    canvas.drawOval(const Rect.fromLTWH(48, 34, 84, 111), skin);
    canvas.drawOval(const Rect.fromLTWH(51, 37, 78, 103), Paint()..color = const Color(0xFFE4B08C));

    // Hairline varies by cut: short buzz, clean fade, taper or textured top.
    final top = Path();
    switch (styleId) {
      case 'buzz':
        top
          ..moveTo(49, 86)
          ..quadraticBezierTo(48, 35, 90, 32)
          ..quadraticBezierTo(133, 32, 132, 86)
          ..lineTo(119, 76)
          ..quadraticBezierTo(90, 68, 61, 78)
          ..close();
        break;
      case 'classic':
        top
          ..moveTo(49, 91)
          ..quadraticBezierTo(41, 49, 69, 35)
          ..quadraticBezierTo(91, 22, 113, 35)
          ..quadraticBezierTo(133, 41, 133, 73)
          ..quadraticBezierTo(117, 62, 106, 54)
          ..quadraticBezierTo(87, 71, 54, 73)
          ..close();
        break;
      case 'slick':
        top
          ..moveTo(48, 91)
          ..quadraticBezierTo(42, 40, 81, 27)
          ..quadraticBezierTo(119, 15, 139, 49)
          ..quadraticBezierTo(124, 39, 105, 47)
          ..quadraticBezierTo(83, 65, 55, 76)
          ..close();
        break;
      case 'curly':
        top
          ..moveTo(48, 91)
          ..quadraticBezierTo(39, 61, 52, 45)
          ..quadraticBezierTo(49, 24, 70, 30)
          ..quadraticBezierTo(81, 11, 96, 29)
          ..quadraticBezierTo(115, 12, 123, 37)
          ..quadraticBezierTo(145, 38, 135, 72)
          ..lineTo(121, 79)
          ..quadraticBezierTo(91, 66, 58, 79)
          ..close();
        break;
      case 'taper':
        top
          ..moveTo(49, 91)
          ..quadraticBezierTo(44, 47, 72, 34)
          ..quadraticBezierTo(94, 18, 118, 38)
          ..quadraticBezierTo(135, 50, 132, 86)
          ..lineTo(119, 75)
          ..quadraticBezierTo(91, 64, 60, 78)
          ..close();
        break;
      case 'crop':
        top
          ..moveTo(48, 91)
          ..lineTo(54, 57)
          ..lineTo(65, 44)
          ..lineTo(73, 50)
          ..lineTo(84, 34)
          ..lineTo(94, 42)
          ..lineTo(106, 30)
          ..lineTo(117, 44)
          ..lineTo(130, 48)
          ..lineTo(134, 88)
          ..lineTo(119, 76)
          ..quadraticBezierTo(88, 66, 59, 80)
          ..close();
        break;
      default:
        top
          ..moveTo(48, 91)
          ..quadraticBezierTo(41, 46, 72, 33)
          ..quadraticBezierTo(96, 18, 119, 37)
          ..quadraticBezierTo(138, 53, 132, 91)
          ..lineTo(119, 78)
          ..quadraticBezierTo(90, 67, 59, 80)
          ..close();
        break;
    }
    canvas.drawPath(top, hair);
    if (styleId == 'curly') {
      for (final point in const [
        Offset(59, 45), Offset(72, 32), Offset(88, 29),
        Offset(104, 31), Offset(120, 46), Offset(77, 48),
        Offset(98, 47),
      ]) {
        canvas.drawCircle(point, 7, hairLight);
      }
    } else if (styleId == 'fade' || styleId == 'mid_fade' || styleId == 'taper') {
      final fadePaint = Paint()
        ..color = const Color(0xFF8F6651).withValues(alpha: .45)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(const Offset(53, 91), const Offset(57, 111), fadePaint);
      canvas.drawLine(const Offset(127, 91), const Offset(123, 111), fadePaint);
      if (styleId == 'mid_fade') {
        canvas.drawLine(const Offset(54, 82), const Offset(59, 105), hair);
        canvas.drawLine(const Offset(126, 82), const Offset(121, 105), hair);
      }
    }

    // Eyebrows, eyes, nose and a restrained smile.
    canvas.drawLine(const Offset(67, 86), const Offset(82, 84), line);
    canvas.drawLine(const Offset(99, 84), const Offset(114, 86), line);
    final eyes = Paint()..color = const Color(0xFF211A18);
    canvas.drawCircle(const Offset(75, 94), 2.6, eyes);
    canvas.drawCircle(const Offset(107, 94), 2.6, eyes);
    final noseLine = Paint()
      ..color = const Color(0xFFB97959)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(91, 96), const Offset(88, 112), noseLine);
    canvas.drawArc(const Rect.fromLTWH(80, 111, 23, 13), .15, 2.8, false, line);

    // Small beard accents on the jawline.
    if (styleId == 'buzz' || styleId == 'fade' || styleId == 'mid_fade') {
      final beard = Paint()
        ..color = const Color(0xFF342522).withValues(alpha: .55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3;
      final jaw = Path()
        ..moveTo(59, 112)
        ..quadraticBezierTo(91, 148, 121, 112);
      canvas.drawPath(jaw, beard);
    }

    // Shirt seam highlights.
    final seam = Paint()
      ..color = const Color(0xFFFFD28A).withValues(alpha: .55)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(89, 161), const Offset(90, 179), seam);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HaircutArtwork oldDelegate) =>
      oldDelegate.styleId != styleId;
}
