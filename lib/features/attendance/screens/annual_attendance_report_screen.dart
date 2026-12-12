import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/enums/user_role.dart';
import '../../auth/services/session_service.dart';

bool _manager(BuildContext context) {
  final user = context.read<SessionService>().currentUser;
  return user != null &&
      (user.hasRole(UserRole.admin) || user.hasRole(UserRole.partner));
}

Future<Map<String, dynamic>> _request(Map<String, dynamic> data) async {
  final result =
      await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable(
            'getAnnualAttendanceReport',
            options: HttpsCallableOptions(
              timeout: const Duration(seconds: 120),
            ),
          )
          .call(data);
  return Map<String, dynamic>.from(result.data as Map);
}

String _date(String value) {
  final date = DateTime.parse(value).toUtc().subtract(const Duration(hours: 3));
  String two(int number) => number.toString().padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year} '
      '${two(date.hour)}:${two(date.minute)}';
}

class AnnualAttendanceReportScreen extends StatefulWidget {
  const AnnualAttendanceReportScreen({super.key});

  @override
  State<AnnualAttendanceReportScreen> createState() =>
      _AnnualAttendanceReportScreenState();
}

class _AnnualAttendanceReportScreenState
    extends State<AnnualAttendanceReportScreen> {
  final int currentYear = DateTime.now()
      .toUtc()
      .subtract(const Duration(hours: 3))
      .year;
  late int year = currentYear;
  bool loading = true;
  String? error;
  String search = '';
  Map<String, dynamic>? report;
  int requestNumber = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => load());
  }

  Future<void> load() async {
    if (!mounted) {
      return;
    }
    final number = ++requestNumber;
    setState(() {
      loading = true;
      error = null;
      report = null;
    });
    try {
      if (!_manager(context)) {
        throw StateError('Acesso exclusivo à gestão.');
      }
      final user = context.read<SessionService>().currentUser!;
      final result = await _request({
        'academyId': user.academyId,
        'year': year,
      });
      if (!mounted || number != requestNumber) {
        return;
      }
      setState(() {
        report = result;
        loading = false;
      });
    } catch (failure) {
      if (mounted && number == requestNumber) {
        setState(() {
          error = failure.toString();
          loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_manager(context)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Ranking anual')),
        body: const Center(child: Text('Acesso exclusivo à gestão.')),
      );
    }
    final rows = ((report?['rows'] as List?) ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final filtered = rows
        .where(
          (row) => row['name'].toString().toLowerCase().contains(
            search.toLowerCase(),
          ),
        )
        .toList();
    final total = rows.fold<int>(
      0,
      (sum, row) => sum + (row['count'] as num).toInt(),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ranking anual'),
        actions: [
          IconButton(
            tooltip: 'Recalcular',
            onPressed: loading ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Text('Ano: '),
                DropdownButton<int>(
                  value: year,
                  items: [
                    for (int value = currentYear; value >= 2000; value--)
                      DropdownMenuItem(value: value, child: Text('$value')),
                  ],
                  onChanged: loading
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => year = value);
                            load();
                          }
                        },
                ),
                const SizedBox(width: 18),
                const Expanded(
                  child: Text('Todos os alunos e todas as turmas'),
                ),
              ],
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SelectableText(error!),
                          TextButton(
                            onPressed: load,
                            child: const Text('Tentar novamente'),
                          ),
                        ],
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      children: [
                        Text(
                          'Consulta: ${_date(report!['generatedAt'] as String)} (Brasília)',
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${rows.length} alunos • $total presenças válidas',
                        ),
                        Text(
                          '${report!['invalid']} invalidadas excluídas • '
                          '${report!['unlinked']} válidas sem aluno cadastrado excluídas',
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Inclui alunos ativos e inativos. QR e chamada manual '
                          'têm o mesmo peso. Empatados compartilham a posição; '
                          'a ordem dos nomes não desempata. Sem presença: sem posição.',
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Este cálculo atualiza a bandeira. No app do aluno, '
                          'a atualização pode levar até cinco minutos.',
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          decoration: const InputDecoration(
                            labelText: 'Buscar aluno',
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (value) => setState(() => search = value),
                        ),
                        const SizedBox(height: 12),
                        if (filtered.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('Nenhum aluno encontrado.'),
                          ),
                        for (final row in filtered)
                          Card(
                            child: ListTile(
                              leading: SizedBox(
                                width: 48,
                                child: Text(
                                  row['position'] == null
                                      ? '—'
                                      : '${row['position']}º',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 22,
                                  ),
                                ),
                              ),
                              title: Text(row['name'].toString()),
                              subtitle: Text(
                                '${row['count']} presenças válidas'
                                '${row['status'] == 'inactive' ? ' • Inativo' : ''}',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => _AttendanceAuditScreen(
                                    academyId: context
                                        .read<SessionService>()
                                        .currentUser!
                                        .academyId,
                                    year: year,
                                    row: row,
                                    cutoff: report!['generatedAt'] as String,
                                    classrooms: Map<String, dynamic>.from(
                                      report!['classrooms'] as Map,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _AttendanceAuditScreen extends StatefulWidget {
  final String academyId;
  final int year;
  final Map<String, dynamic> row;
  final String cutoff;
  final Map<String, dynamic> classrooms;
  const _AttendanceAuditScreen({
    required this.academyId,
    required this.year,
    required this.row,
    required this.cutoff,
    required this.classrooms,
  });

  @override
  State<_AttendanceAuditScreen> createState() => _AttendanceAuditScreenState();
}

class _AttendanceAuditScreenState extends State<_AttendanceAuditScreen> {
  final List<Map<String, dynamic>> entries = [];
  bool loading = true;
  bool finished = false;
  String? cursor;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => load());
  }

  Future<void> load() async {
    if (!mounted || finished) {
      return;
    }
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (!_manager(context)) {
        throw StateError('Acesso exclusivo à gestão.');
      }
      final result = await _request({
        'academyId': widget.academyId,
        'year': widget.year,
        'studentId': widget.row['id'],
        'cutoff': widget.cutoff,
        if (cursor != null) 'cursor': cursor,
      });
      if (!mounted) {
        return;
      }
      setState(() {
        entries.addAll(
          (result['entries'] as List).map(
            (entry) => Map<String, dynamic>.from(entry as Map),
          ),
        );
        cursor = result['nextCursor'] as String?;
        finished = cursor == null;
        loading = false;
      });
    } catch (failure) {
      if (mounted) {
        setState(() {
          loading = false;
          error = failure.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.row['name'].toString())),
      body: !_manager(context)
          ? const Center(child: Text('Acesso exclusivo à gestão.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  '${widget.year} • ${widget.row['count']} presenças válidas na consulta',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Horários de Brasília. Invalidadas não contam. '
                  'Se algum registro for corrigido durante a conferência, '
                  'volte e recalcule o relatório.',
                ),
                const SizedBox(height: 12),
                for (final entry in entries)
                  Card(
                    child: ListTile(
                      leading: Icon(
                        entry['isValid'] == true
                            ? Icons.check_circle_outline
                            : Icons.cancel_outlined,
                        color: entry['isValid'] == true
                            ? Colors.green
                            : Colors.red,
                      ),
                      title: Text(_date(entry['dateTime'] as String)),
                      subtitle: Text(
                        '${widget.classrooms[entry['classroomId']] ?? entry['classroomId']}\n'
                        '${entry['source'] == 'qrCode'
                            ? 'QR'
                            : entry['source'] == 'manual'
                            ? 'Manual'
                            : 'Importada'}'
                        ' • ${entry['isValid'] == true ? 'Válida' : 'Invalidada'}\n'
                        'Registro: ${entry['id']}',
                      ),
                      isThreeLine: true,
                    ),
                  ),
                if (loading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: CircularProgressIndicator(),
                    ),
                  ),
                if (error != null) SelectableText(error!),
                if (!loading && !finished)
                  TextButton(
                    onPressed: load,
                    child: Text(
                      error != null ? 'Tentar novamente' : 'Carregar mais',
                    ),
                  ),
                if (finished)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      '${entries.where((entry) => entry['isValid'] == true).length} '
                      'válidas e ${entries.where((entry) => entry['isValid'] != true).length} '
                      'invalidadas conferidas.',
                    ),
                  ),
              ],
            ),
    );
  }
}
