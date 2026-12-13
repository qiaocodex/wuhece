/// 物品表单：新增 / 编辑（对应 Web 版 items.js 的 openItemForm）
///
/// v1.8 起在原有字段上增加：物品类型、配置、用处、购入渠道，以及「闲鱼转卖」
/// 区（是否挂闲鱼 / 在售价格 / 是否已售出 / 出售日期 / 售出到账金额）。
/// 「单价」改称「购入价格」；售出复用处置日期与残值字段。
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../services/dates.dart';
import '../../services/format.dart';
import '../../services/image_service.dart';
import '../../store/app_store.dart';
import '../theme.dart';
import '../widgets.dart';

/// 打开物品表单（item 为空表示新增）
Future<void> openItemForm(BuildContext context, [Item? item]) {
  return showResponsive<void>(
    context,
    maxWidth: 680,
    builder: (_) => _ItemFormBody(item: item),
  );
}

class _ItemFormBody extends StatefulWidget {
  const _ItemFormBody({this.item});

  final Item? item;

  @override
  State<_ItemFormBody> createState() => _ItemFormBodyState();
}

class _ItemFormBodyState extends State<_ItemFormBody> {
  final _nameCtrl = TextEditingController();
  final _typeCtrl = TextEditingController();
  final _specCtrl = TextEditingController();
  final _purposeCtrl = TextEditingController();
  final _channelCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _warrantyCtrl = TextEditingController();
  final _tagsCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _disposalPriceCtrl = TextEditingController();
  final _listingPriceCtrl = TextEditingController();
  final _soldPriceCtrl = TextEditingController();

  late String _categoryId;
  late String _status;
  String _spaceId = '';
  String? _purchaseDate;
  String? _disposedAt;
  String? _image;
  bool _saving = false;

  // 闲鱼转卖
  bool _xianyuListed = false;
  bool _sold = false;
  String? _soldAt;

  /// 勾选「已售出」前的状态，取消勾选时恢复
  String? _statusBeforeSold;

  @override
  void initState() {
    super.initState();
    final store = AppStore.instance;
    final item = widget.item;
    _nameCtrl.text = item?.name ?? '';
    _qtyCtrl.text = (item?.quantity ?? 1).toString();
    _priceCtrl.text = item != null && item.price > 0 ? _trimNum(item.price) : '';
    _warrantyCtrl.text = (item?.warrantyMonths ?? 0).toString();
    _tagsCtrl.text = (item?.tags ?? const []).join('，');
    _noteCtrl.text = item?.note ?? '';
    _categoryId = item?.categoryId ?? (store.categories.isNotEmpty ? store.categories.first.id : '');
    _status = item?.status ?? 'in_use';
    _spaceId = item?.spaceId ?? '';
    _purchaseDate = item?.purchaseDate ?? (item == null ? toISODate() : null);
    _disposedAt = item?.disposedAt ?? (item == null ? toISODate() : null);
    _disposalPriceCtrl.text =
        item != null && item.disposalPrice != null && item.disposalPrice! > 0
            ? _trimNum(item.disposalPrice!)
            : '';
    _image = item?.image;

    _typeCtrl.text = item?.typeName ?? '';
    _specCtrl.text = item?.spec ?? '';
    _purposeCtrl.text = item?.purpose ?? '';
    _channelCtrl.text = item?.purchaseChannel ?? '';
    _xianyuListed = item?.xianyuListed ?? false;
    _listingPriceCtrl.text = _numText(item?.listingPrice);
    _sold = item?.sold ?? false;
    // 已售出的物品：出售日期 / 到账金额即处置日期 / 残值
    _soldAt = _sold ? item?.disposedAt : null;
    _soldPriceCtrl.text = _sold ? _numText(item?.disposalPrice) : '';
  }

  static String _trimNum(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// 金额回填：0 或空显示为空
  static String _numText(double? v) => v != null && v > 0 ? _trimNum(v) : '';

  /// 金额输入：空白或负数视为未填
  static double? _parseMoney(String text) {
    final clean = text.trim().replaceAll(',', '');
    if (clean.isEmpty) return null;
    final value = double.tryParse(clean);
    return value != null && value >= 0 ? value : null;
  }

  @override
  void dispose() {
    for (final c in [
      _nameCtrl, _typeCtrl, _specCtrl, _purposeCtrl, _channelCtrl,
      _qtyCtrl, _priceCtrl, _warrantyCtrl, _tagsCtrl, _noteCtrl,
      _disposalPriceCtrl, _listingPriceCtrl, _soldPriceCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage() async {
    final url = await pickImageAsDataUrl(context);
    if (url != null) setState(() => _image = url);
  }

  /// 日期选择（[current] 为当前值，选中后写入 [current] 的 setter）
  Future<void> _pickDate(String? current, String help, ValueSetter<String> onPicked) async {
    final now = DateTime.now();
    final first = DateTime(1950);
    final last = DateTime(now.year + 1, 12, 31);
    // 初值须落在可选范围内，否则日期选择器会断言失败
    var initial = DateTime.tryParse(current ?? '') ?? now;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: help,
    );
    if (picked != null) setState(() => onPicked(toISODate(picked)));
  }

  /* ------------------------- 状态与转卖联动 ------------------------- */

  void _setStatus(String status) {
    setState(() {
      // 已售出的物品离开「已处理」：视为撤销出售
      if (_sold && status != 'discarded') {
        _sold = false;
        _soldAt = null;
        _soldPriceCtrl.clear();
        _statusBeforeSold = null;
      }
      // 待购 = 还没买：不带购入日期；转为已拥有时补上今天
      if (status == 'wishlist') {
        _purchaseDate = null;
      } else if (_status == 'wishlist' && _purchaseDate == null) {
        _purchaseDate = toISODate();
      }
      _status = status;
    });
  }

  void _setSold(bool sold) {
    setState(() {
      _sold = sold;
      if (sold) {
        if (_status != 'discarded') _statusBeforeSold = _status;
        _status = 'discarded';
        _soldAt ??= toISODate();
      } else {
        _status = _statusBeforeSold ?? 'idle';
        _statusBeforeSold = null;
        _soldAt = null;
        _soldPriceCtrl.clear();
      }
    });
  }

  /* ------------------------- 保存 ------------------------- */

  void _save() {
    if (_saving) return;
    final store = AppStore.instance;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      toast(context, '请填写物品名称', error: true);
      return;
    }
    final quantity = int.tryParse(_qtyCtrl.text.trim()) ?? 1;
    final price = double.tryParse(_priceCtrl.text.trim().replaceAll(',', '')) ?? 0;
    final warranty = int.tryParse(_warrantyCtrl.text.trim()) ?? 0;
    final tags = parseTags(_tagsCtrl.text);
    final note = _noteCtrl.text.trim();
    final disposePrice =
        double.tryParse(_disposalPriceCtrl.text.trim().replaceAll(',', ''));

    final typeName = _typeCtrl.text.trim();
    final spec = _specCtrl.text.trim();
    final purpose = _purposeCtrl.text.trim();
    final channel = _channelCtrl.text.trim();
    final sold = _sold;
    final listingPrice = _parseMoney(_listingPriceCtrl.text);
    final soldPrice = _parseMoney(_soldPriceCtrl.text);
    // 售出后不再在售
    final xianyuListed = _xianyuListed && !sold;
    final disposed = sold || _status == 'discarded';

    setState(() => _saving = true);
    if (widget.item != null) {
      final edited = widget.item!.copy()
        ..name = name
        ..categoryId = _categoryId
        ..typeName = typeName
        ..spaceId = _spaceId.isEmpty ? null : _spaceId
        ..tags = tags
        ..quantity = quantity < 1 ? 1 : quantity
        ..price = price < 0 ? 0 : price
        ..purchaseDate = _purchaseDate
        ..warrantyMonths = warranty < 0 ? 0 : warranty
        ..status = sold ? 'discarded' : _status
        ..disposedAt = !disposed
            ? null
            : sold
                ? _soldAt
                : _disposedAt
        ..disposalPrice = !disposed
            ? null
            : sold
                ? soldPrice
                : (disposePrice != null && disposePrice >= 0 ? disposePrice : null)
        ..image = _image
        ..note = note
        ..spec = spec
        ..purpose = purpose
        ..purchaseChannel = channel
        ..xianyuListed = xianyuListed
        ..listingPrice = listingPrice
        ..sold = sold;
      store.updateItem(widget.item!.id, edited);
      toast(context, '已保存修改');
    } else {
      store.addItem(
        name: name,
        categoryId: _categoryId,
        typeName: typeName,
        spaceId: _spaceId.isEmpty ? null : _spaceId,
        status: _status,
        quantity: quantity,
        price: price,
        purchaseDate: _purchaseDate,
        warrantyMonths: warranty,
        tags: tags,
        note: note,
        image: _image,
        disposedAt: !disposed
            ? null
            : sold
                ? _soldAt
                : _disposedAt,
        disposalPrice: !disposed
            ? null
            : sold
                ? soldPrice
                : (disposePrice != null && disposePrice >= 0 ? disposePrice : null),
        spec: spec,
        purpose: purpose,
        purchaseChannel: channel,
        xianyuListed: xianyuListed,
        listingPrice: listingPrice,
        sold: sold,
      );
      toast(context, sold ? '物品已入库（已售出）' : '物品已入库');
    }
    Navigator.pop(context);
  }

  /* ------------------------- 界面 ------------------------- */

  /// 状态下拉：由 kStatusMeta 生成；物品带着列表外的状态值时补一项，避免下拉断言失败
  List<DropdownMenuItem<String>> _statusItems() {
    final items = [
      for (final entry in kStatusMeta.entries)
        DropdownMenuItem(value: entry.key, child: Text(entry.value.label)),
    ];
    if (!kStatusMeta.containsKey(_status)) {
      items.add(DropdownMenuItem(value: _status, child: Text(_status)));
    }
    return items;
  }

  /// 日期格（未启用时置灰、不可点）；选中后由 [onPicked] 写回状态
  Widget _dateField(String? value, String help, {required bool enabled, required ValueSetter<String> onPicked}) {
    return InkWell(
      onTap: enabled ? () => _pickDate(value, help, onPicked) : null,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          suffixIcon: Icon(
            Icons.calendar_today_outlined,
            size: 16,
            color: enabled ? context.gc.muted : context.gc.muted2,
          ),
        ),
        child: Text(
          value == null ? '未设置' : formatDate(value),
          style: TextStyle(
            fontSize: 13.5,
            color: !enabled || value == null ? context.gc.muted2 : context.gc.ink,
          ),
        ),
      ),
    );
  }

  /// 开关格（与输入框等高，便于并排）
  Widget _switchField(String label, bool value, ValueChanged<bool> onChanged, String onText, String offText) {
    return FormField2(
      label: label,
      child: SizedBox(
        height: 45,
        child: Row(
          children: [
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: context.gc.primary,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            const SizedBox(width: 6),
            Text(
              value ? onText : offText,
              style: TextStyle(fontSize: 13, color: context.gc.inkSoft),
            ),
          ],
        ),
      ),
    );
  }

  /// 在售价格 / 售出到账金额 相对购入价格的差额提示
  String? _diffHint(double? amount) {
    final price = double.tryParse(_priceCtrl.text.trim().replaceAll(',', ''));
    if (amount == null || price == null || price <= 0) return null;
    final diff = amount - price;
    if (diff.abs() < 0.005) return '与购入价格相同';
    return diff < 0 ? '比购入价格低 ${money(-diff)}' : '比购入价格高 ${money(diff)}';
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, left: 12),
      child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: context.gc.primary)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    final spaceRows = store.flattenSpaces();
    final showDisposal = _status == 'discarded' && !_sold;
    final types = store.typesForCategory(_categoryId);
    final currentType = _typeCtrl.text.trim();

    // 字段与「是否占满整行」同步登记，避免 FormGrid 两张表错位
    final fields = <Widget>[];
    final fullWidths = <bool>[];
    void field(Widget child, {bool full = false}) {
      fields.add(child);
      fullWidths.add(full);
    }

    field(
      FormField2(
        label: '分类',
        child: SelectField<String>(
          value: _categoryId,
          items: [
            for (final c in store.categories)
              DropdownMenuItem(value: c.id, child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => _categoryId = v ?? _categoryId),
        ),
      ),
    );
    field(
      FormField2(
        label: '物品类型',
        hint: types.isEmpty ? null : '点选该分类下已有的类型，或直接输入新类型',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              controller: _typeCtrl,
              maxLength: 20,
              decoration: const InputDecoration(hintText: '例如：手机、笔记本、锅具', counterText: ''),
              onChanged: (_) => setState(() {}),
            ),
            if (types.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final type in types.take(6))
                    PillChip(
                      label: type,
                      active: currentType == type,
                      onTap: () => setState(() => _typeCtrl.text = type),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
    field(
      FormField2(
        label: '状态',
        child: SelectField<String>(
          value: _status,
          items: _statusItems(),
          onChanged: (v) => _setStatus(v ?? _status),
        ),
      ),
    );
    field(
      FormField2(
        label: '存放位置',
        child: SelectField<String>(
          value: _spaceId,
          items: [
            const DropdownMenuItem(value: '', child: Text('未归位')),
            if (spaceRows.isEmpty)
              const DropdownMenuItem(value: '__none__', child: Text('暂无空间，先去「空间」创建')),
            for (final row in spaceRows)
              DropdownMenuItem(
                value: row.space.id,
                child: Text(
                  '${'　' * row.depth}${row.depth > 0 ? '└ ' : ''}${row.space.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(() => _spaceId = v ?? ''),
        ),
      ),
    );
    if (showDisposal) {
      field(
        FormField2(
          label: '处置日期',
          child: _dateField(
            _disposedAt,
            '选择处置日期',
            enabled: true,
            onPicked: (picked) => _disposedAt = picked,
          ),
        ),
      );
      field(
        FormField2(
          label: '残值（元，可空）',
          child: TextField(
            controller: _disposalPriceCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(hintText: '卖出 / 回收所得'),
          ),
        ),
      );
    }
    field(
      FormField2(
        label: '数量',
        child: TextField(
          controller: _qtyCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
      ),
    );
    field(
      FormField2(
        label: '购入价格（元）',
        child: TextField(
          controller: _priceCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: '0'),
          onChanged: (_) => setState(() {}),
        ),
      ),
    );
    field(
      FormField2(
        label: '购入日期',
        child: _dateField(
          _purchaseDate,
          '选择购入日期',
          enabled: true,
          onPicked: (picked) => _purchaseDate = picked,
        ),
      ),
    );
    field(
      FormField2(
        label: '保修期（月）',
        child: TextField(
          controller: _warrantyCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
      ),
    );
    field(
      FormField2(
        label: '购入渠道',
        child: TextField(
          controller: _channelCtrl,
          maxLength: 20,
          decoration: const InputDecoration(hintText: '例如：京东、淘宝、线下门店', counterText: ''),
        ),
      ),
    );
    field(
      FormField2(
        label: '标签',
        hint: '标签可用于快速筛选与搜索',
        child: TextField(
          controller: _tagsCtrl,
          decoration: const InputDecoration(hintText: '用逗号分隔，例如：冬季，通勤，礼物'),
        ),
      ),
    );
    field(
      FormField2(
        label: '配置',
        child: TextField(
          controller: _specCtrl,
          maxLength: 60,
          decoration: const InputDecoration(hintText: '规格 / 型号，例如：16G+512G 银色', counterText: ''),
        ),
      ),
      full: true,
    );
    field(
      FormField2(
        label: '用处',
        child: TextField(
          controller: _purposeCtrl,
          maxLength: 60,
          decoration: const InputDecoration(hintText: '用来做什么，例如：通勤背、备用机', counterText: ''),
        ),
      ),
      full: true,
    );
    field(
      FormField2(
        label: '备注',
        child: TextField(
          controller: _noteCtrl,
          maxLines: 4,
          minLines: 3,
          decoration: const InputDecoration(hintText: '记录保存方式、配件位置、借用情况等'),
        ),
      ),
      full: true,
    );

    field(_sectionTitle('闲鱼转卖'), full: true);
    field(_switchField('是否挂闲鱼', _xianyuListed, (v) => setState(() => _xianyuListed = v), '已挂出在售', '未挂出'));
    field(
      FormField2(
        label: '在售价格（元）',
        hint: _xianyuListed ? _diffHint(_parseMoney(_listingPriceCtrl.text)) : null,
        child: TextField(
          controller: _listingPriceCtrl,
          enabled: _xianyuListed,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: '挂出的标价'),
          onChanged: (_) => setState(() {}),
        ),
      ),
    );
    field(_switchField('是否已售出', _sold, _setSold, '已售出', '未售出'));
    field(
      FormField2(
        label: '出售日期',
        child: _dateField(
          _soldAt,
          '选择出售日期',
          enabled: _sold,
          onPicked: (picked) => _soldAt = picked,
        ),
      ),
    );
    field(
      FormField2(
        label: '售出到账金额（元）',
        hint: _sold ? _diffHint(_parseMoney(_soldPriceCtrl.text)) : null,
        child: TextField(
          controller: _soldPriceCtrl,
          enabled: _sold,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: '实际收到的钱'),
          onChanged: (_) => setState(() {}),
        ),
      ),
    );

    return FormScaffold(
      title: widget.item != null ? '编辑物品' : '新增物品',
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _save, child: Text(widget.item != null ? '保存修改' : '保存物品')),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _photoSection(),
          const SizedBox(height: 14),
          FormField2(
            label: '物品名称 *',
            child: TextField(
              controller: _nameCtrl,
              maxLength: 60,
              decoration: const InputDecoration(hintText: '例如：羊毛大衣、MacBook Air', counterText: ''),
            ),
          ),
          const SizedBox(height: 14),
          FormGrid(fullWidths: fullWidths, children: fields),
        ],
      ),
    );
  }

  Widget _photoSection() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 86,
          height: 86,
          decoration: BoxDecoration(
            color: context.gc.surfaceSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.gc.lineStrong),
          ),
          child: _image != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: ItemThumb(image: _image, color: context.gc.muted, size: 86, iconSize: 30),
                )
              : Icon(Icons.photo_camera_outlined, size: 24, color: context.gc.muted2),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickImage,
                    icon: const Icon(Icons.photo_camera_outlined, size: 14),
                    label: const Text('选择照片'),
                  ),
                  if (_image != null) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => setState(() => _image = null),
                      child: const Text('移除'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '图片会压缩后保存在本地，不上传服务器',
                style: TextStyle(fontSize: 11, color: context.gc.muted2),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
