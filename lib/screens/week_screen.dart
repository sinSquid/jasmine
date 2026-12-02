import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/basic/commons.dart';
import 'package:jasmine/screens/components/comic_pager.dart';
import 'package:jasmine/screens/components/content_builder.dart';

import '../basic/entities.dart';
import '../basic/methods.dart';

class WeekScreen extends StatefulWidget {
  const WeekScreen({super.key});

  @override
  State<WeekScreen> createState() => _WeekScreenState();
}

class _WeekScreenState extends State<WeekScreen> {
  late Future<WeekData> _weekData;
  late Key _key;

  @override
  void initState() {
    _weekData = methods.week(0);
    _weekData.ignore();
    _key = UniqueKey();
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("每周必看")),
      body: ContentBuilder<WeekData>(
        key: _key,
        future: _weekData,
        onRefresh: () async {
          _weekData = methods.week(0);
          _weekData.ignore();
          _key = UniqueKey();
          setState(() {});
        },
        successBuilder: (context, data) {
          return WeekContent(
            key: ObjectKey(data.requireData),
            data: data.requireData,
          );
        },
      ),
    );
  }
}

class WeekContent extends StatefulWidget {
  final WeekData data;
  const WeekContent({super.key, required this.data});

  @override
  State<WeekContent> createState() => _WeekContentState();
}

class _WeekContentState extends State<WeekContent>
    with TickerProviderStateMixin {
  late TabController _tabController;
  late String _categoryId;
  late String _typeId;
  late List<WeekCategory> _categories;
  late List<WeekType> _types;

  void _setData() {
    final categoryIds = <String>{};
    final typeIds = <String>{};
    _categories = widget.data.categories
        .where((category) => categoryIds.add(category.id))
        .toList();
    _types = widget.data.types.where((type) => typeIds.add(type.id)).toList();
    _categoryId = _categories.isEmpty ? '' : _categories.first.id;
    _typeId = _types.isEmpty ? '' : _types.last.id;
    _tabController = TabController(length: _types.length, vsync: this);
  }

  @override
  void initState() {
    super.initState();
    _setData();
  }

  @override
  void didUpdateWidget(covariant WeekContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.data, widget.data)) {
      _tabController.dispose();
      _setData();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_categories.isEmpty || _types.isEmpty) {
      return const Center(child: Text('暂无每周必看内容'));
    }
    final categoryId = _categoryId;
    final typeId = _typeId;
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: Container()),
            Container(
              margin: const EdgeInsets.all(10),
              child: DropdownButton<String>(
                underline: Container(),
                value: _categoryId,
                items: _categories
                    .map(
                      (e) => DropdownMenuItem(value: e.id, child: Text(e.time)),
                    )
                    .toList(),
                onChanged: (value) {
                  setState(() {
                    _categoryId = value ?? _categoryId;
                  });
                },
              ),
            ),
            Container(width: 30, color: Theme.of(context).colorScheme.primary),
          ],
        ),
        TabBar(
          controller: _tabController,
          tabs: _types.reversed.map((e) => Text(e.title)).toList(),
          onTap: (index) {
            setState(() {
              _typeId = _types.reversed.toList()[index].id;
            });
          },
        ),
        Container(height: 15),
        Expanded(
          child: ComicPager(
            key: Key("WeekFilter_${_categoryId}_${_typeId}"),
            onPage: (int page) async {
              final response = await methods.weekFilter(
                categoryId,
                typeId,
                page,
              );
              return InnerComicPage(total: response.total, list: response.list);
            },
            appendList: [_buildNextCard()],
          ),
        ),
      ],
    );
  }

  Widget _buildNextCard() {
    return GestureDetector(
      onTap: () {
        bool found = false;
        for (var category in _categories) {
          if (found) {
            setState(() {
              _categoryId = category.id;
            });
            return;
          }
          if (category.id == _categoryId) {
            _categoryId = category.id;
            found = true;
          }
        }
        defaultToast(context, "没有更多了");
      },
      child: Card(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.only(top: 10, bottom: 10),
              child: const Icon(TablerIcons.arrowRightCircle),
            ),
            const Text('下一页'),
          ],
        ),
      ),
    );
  }
}
