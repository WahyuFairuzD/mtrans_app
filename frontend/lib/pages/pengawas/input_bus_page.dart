import 'package:flutter/material.dart';
import '../../models/bus_wash.dart';
import '../../models/master_data.dart';
import '../../models/work.dart';
import '../../services/api_exception.dart';
import '../../services/auth_service.dart';
import '../../services/job_service.dart';
import '../../services/master_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/dialogs.dart';
import '../../utils/wib.dart';
import '../../widgets/branch_badge.dart';
import '../../widgets/checklist_group_list.dart';
import '../../widgets/error_state.dart';
import '../../widgets/unit_form_sheet.dart';
import '../../widgets/unit_picker_sheet.dart';

/// Batas mundur susulan, sama dengan validasi server.
const int kMaxBackdateDays = 90;

class InputBusPage extends StatefulWidget {
  /// true: catat bus yang lupa diinput pada tanggal lampau. Pekerjaan langsung
  /// dianggap selesai (unit keluar) supaya ikut tertagih di invoice periode itu.
  final bool backdated;

  const InputBusPage({super.key, this.backdated = false});

  @override
  State<InputBusPage> createState() => _InputBusPageState();
}

class _InputBusPageState extends State<InputBusPage> {
  final TextEditingController _note = TextEditingController();

  List<BusUnit> _units = [];
  List<ServiceTypeItem> _services = [];
  String? _branchName;

  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  String? _unitId;
  String? _serviceId;

  /// Tanggal susulan (tanpa jam) beserta jam masuk dan jam keluar WIB.
  DateTime? _date;
  TimeOfDay _enteredTime = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay _exitedTime = const TimeOfDay(hour: 17, minute: 0);

  /// Checklist jenis layanan terpilih; Pengawas yang mencatat susulan juga
  /// yang mencentangnya.
  List<ChecklistItem> _checklist = [];
  bool _checklistLoading = false;
  String? _checklistError;

  Iterable<ChecklistItem> get _missingRequired =>
      _checklist.where((item) => item.isRequired && !item.isDone);

  String get _title =>
      widget.backdated ? 'Input Bus yang Terlewat' : 'Input Bus Datang';

  bool get _valid {
    if (_unitId == null || _serviceId == null || _saving) return false;
    if (!widget.backdated) return true;
    if (_date == null) return false;
    if (_checklistLoading || _checklistError != null) return false;
    if (_missingRequired.isNotEmpty) return false;
    return _minutes(_exitedTime) > _minutes(_enteredTime);
  }

  static int _minutes(TimeOfDay time) => time.hour * 60 + time.minute;

  /// Waktu masuk/keluar susulan di tanggal yang dipilih.
  DateTime get _enteredAt => DateTime(
    _date!.year,
    _date!.month,
    _date!.day,
    _enteredTime.hour,
    _enteredTime.minute,
  );

  DateTime get _exitedAt => DateTime(
    _date!.year,
    _date!.month,
    _date!.day,
    _exitedTime.hour,
    _exitedTime.minute,
  );

  BusUnit? get _selectedUnit {
    for (final unit in _units) {
      if (unit.id == _unitId) return unit;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });

    try {
      final master = MasterService.instance;
      final (units, services, branches) = await (
        master.fetchUnits(),
        master.fetchServiceTypes(),
        master.fetchBranches(),
      ).wait;

      if (!mounted) return;

      // Cabang Pengawas ditetapkan di akunnya; di sini hanya ditampilkan.
      final branchId = AuthService.instance.user?.branchId;
      String? branchName;
      for (final branch in branches) {
        if (branch.id == branchId) branchName = branch.name;
      }

      setState(() {
        _units = units;
        _services = services;
        _branchName = branchName;
        if (services.length == 1) _serviceId = services.first.id;
      });

      if (widget.backdated && _serviceId != null) {
        await _loadChecklist(_serviceId!);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _loadError = 'Gagal memuat data. Coba lagi.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Muat checklist master untuk jenis layanan terpilih. Item yang wajib
  /// harus dicentang sebelum susulan bisa disimpan.
  Future<void> _loadChecklist(String serviceTypeId) async {
    setState(() {
      _checklistLoading = true;
      _checklistError = null;
      _checklist = [];
    });

    try {
      final items = await MasterService.instance.fetchChecklistMaster(
        serviceTypeId,
      );
      if (!mounted) return;
      setState(() => _checklist = items);
    } on ApiException catch (e) {
      if (mounted) setState(() => _checklistError = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _checklistError = 'Gagal memuat checklist.');
      }
    } finally {
      if (mounted) setState(() => _checklistLoading = false);
    }
  }

  void _toggleChecklist(ChecklistItem item, bool value) {
    setState(() {
      _checklist = [
        for (final current in _checklist)
          current.id == item.id ? current.copyWith(isDone: value) : current,
      ];
    });
  }

  Future<void> _pickUnit() async {
    if (_units.isEmpty) {
      showSnack(context, 'Belum ada unit. Tambahkan unit terlebih dahulu.');
      return;
    }

    final picked = await showUnitPickerSheet(
      context,
      units: _units,
      selectedId: _unitId,
    );
    if (picked == null || !mounted) return;

    setState(() => _unitId = picked.id);
  }

  Future<void> _addUnit() async {
    final unit = await showUnitFormSheet(context);
    if (unit == null || !mounted) return;

    setState(() {
      _units = [..._units, unit]
        ..sort((a, b) => a.armadaName.compareTo(b.armadaName));
      _unitId = unit.id;
    });
  }

  Future<void> _save() async {
    if (!_valid) return;

    setState(() => _saving = true);

    try {
      final note = _note.text.trim();
      final jobs = JobService.instance;

      final bus = widget.backdated
          ? await jobs.createBackdatedJob(
              unitId: _unitId!,
              serviceTypeId: _serviceId!,
              enteredAt: wibIsoOf(_enteredAt),
              exitedAt: wibIsoOf(_exitedAt),
              initialNote: note.isEmpty ? null : note,
              checklistItemIds: [
                for (final item in _checklist)
                  if (item.isDone) item.id,
              ],
            )
          : await jobs.createJob(
              unitId: _unitId!,
              serviceTypeId: _serviceId!,
              initialNote: note.isEmpty ? null : note,
            );

      if (!mounted) return;
      Navigator.pop<BusWash>(context, bus);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (_) {
      if (mounted) showSnack(context, 'Terjadi kesalahan. Coba lagi.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickDate() async {
    final today = todayWib();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? today.subtract(const Duration(days: 1)),
      firstDate: today.subtract(const Duration(days: kMaxBackdateDays)),
      // Hanya tanggal lampau: bus hari ini memakai Input Bus Datang.
      lastDate: today.subtract(const Duration(days: 1)),
      helpText: 'Pilih tanggal bus masuk',
    );
    if (picked == null || !mounted) return;
    setState(() => _date = picked);
  }

  Future<void> _pickTime({required bool entered}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: entered ? _enteredTime : _exitedTime,
      helpText: entered ? 'Jam masuk' : 'Jam keluar',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (entered) {
        _enteredTime = picked;
      } else {
        _exitedTime = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(_title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(title: Text(_title)),
        body: ErrorState(message: _loadError!, onRetry: _load),
      );
    }

    final unit = _selectedUnit;

    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_branchName != null) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: BranchBadge(name: _branchName!),
            ),
            const SizedBox(height: 16),
          ],
          if (widget.backdated) ...[
            const _BackdatedNotice(),
            const SizedBox(height: 16),
          ],
          InkWell(
            onTap: _pickUnit,
            borderRadius: BorderRadius.circular(12),
            child: InputDecorator(
              decoration:
                  filledInputDecoration('Unit (nama armada · plat)').copyWith(
                    suffixIcon: const Icon(Icons.expand_more),
                  ),
              child: unit == null
                  ? const Text(
                      'Pilih unit',
                      style: TextStyle(color: AppColors.textSecondary),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          unit.armadaName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          unit.plateNumber,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  unit != null
                      ? 'Jenis: ${unit.vehicleType.label}'
                      : (_units.isEmpty
                            ? 'Belum ada unit. Tambahkan dulu.'
                            : ''),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _addUnit,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Unit baru'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('svc-$_serviceId'),
            initialValue: _serviceId,
            isExpanded: true,
            decoration: filledInputDecoration('Jenis Layanan'),
            items: _services
                .map(
                  (s) => DropdownMenuItem<String>(
                    value: s.id,
                    child: Text(s.name),
                  ),
                )
                .toList(),
            onChanged: (value) {
              setState(() => _serviceId = value);
              if (widget.backdated && value != null) _loadChecklist(value);
            },
          ),
          if (widget.backdated) ...[
            const SizedBox(height: 20),
            Row(
              children: [
                const Text(
                  'Checklist Pekerjaan',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                if (_checklist.isNotEmpty)
                  Text(
                    '${_checklist.where((i) => i.isDone).length}/${_checklist.length}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Centang pekerjaan yang sudah dilakukan pada bus ini.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 10),
            if (_checklistLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                ),
              )
            else if (_checklistError != null)
              Column(
                children: [
                  Text(
                    _checklistError!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _serviceId == null
                        ? null
                        : () => _loadChecklist(_serviceId!),
                    child: const Text('Coba lagi'),
                  ),
                ],
              )
            else if (_checklist.isEmpty)
              const Text(
                'Belum ada checklist untuk jenis layanan ini.',
                style: TextStyle(color: AppColors.textSecondary),
              )
            else
              ChecklistGroupList(items: _checklist, onToggle: _toggleChecklist),
            if (_missingRequired.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Masih ada ${_missingRequired.length} item wajib yang belum dicentang.',
                style: const TextStyle(fontSize: 12, color: AppColors.brand),
              ),
            ],
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            maxLines: 3,
            maxLength: 500,
            decoration: filledInputDecoration(
              'Catatan kondisi awal (opsional)',
              multiline: true,
            ),
          ),
          if (widget.backdated) ...[
            const SizedBox(height: 4),
            _PickerField(
              label: 'Tanggal',
              icon: Icons.event,
              value: _date == null ? null : wibDateLong(_date!),
              hint: 'Pilih tanggal bus masuk',
              onTap: _pickDate,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _PickerField(
                    label: 'Jam masuk',
                    icon: Icons.login,
                    value: wibClock(_enteredTime),
                    onTap: () => _pickTime(entered: true),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _PickerField(
                    label: 'Jam keluar',
                    icon: Icons.logout,
                    value: wibClock(_exitedTime),
                    onTap: () => _pickTime(entered: false),
                  ),
                ),
              ],
            ),
            if (_date != null &&
                _minutes(_exitedTime) <= _minutes(_enteredTime)) ...[
              const SizedBox(height: 8),
              const Text(
                'Jam keluar harus setelah jam masuk.',
                style: TextStyle(fontSize: 12, color: AppColors.brand),
              ),
            ],
          ] else
            const Row(
              children: [
                Icon(Icons.schedule, size: 16, color: AppColors.textSecondary),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Waktu masuk dicatat otomatis saat disimpan.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _valid ? _save : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(widget.backdated ? 'Simpan Susulan' : 'Simpan'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Catatan singkat di atas form susulan.
class _BackdatedNotice extends StatelessWidget {
  const _BackdatedNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6E5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF3DFB8)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: Color(0xFF9A6B00)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Bus ini dicatat sebagai sudah selesai pada tanggal yang dipilih, '
              'sehingga ikut tertagih di invoice periode tersebut.',
              style: TextStyle(fontSize: 12, color: Color(0xFF7A5500)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Baris isian yang membuka pemilih tanggal atau jam.
class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.icon,
    required this.value,
    required this.onTap,
    this.hint,
  });

  final String label;
  final IconData icon;
  final String? value;
  final String? hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          suffixIcon: Icon(icon, size: 20),
        ),
        child: Text(
          value ?? hint ?? '-',
          style: TextStyle(
            color: value == null ? AppColors.textSecondary : null,
          ),
        ),
      ),
    );
  }
}
