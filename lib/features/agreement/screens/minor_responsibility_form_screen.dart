import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../auth/services/session_service.dart';
import '../../student/models/student.dart';
import '../../student/repository/student_repository.dart';
import '../models/document_assignment.dart';
import '../models/document_enums.dart';

class MinorResponsibilityFormScreen extends StatefulWidget {
  final DocumentAssignment assignment;
  final Map<String, dynamic>? initialData;

  const MinorResponsibilityFormScreen({
    super.key,
    required this.assignment,
    this.initialData,
  });

  @override
  State<MinorResponsibilityFormScreen> createState() =>
      _MinorResponsibilityFormScreenState();
}

class _MinorResponsibilityFormScreenState
    extends State<MinorResponsibilityFormScreen> {
  final formKey = GlobalKey<FormState>();
  final birth = TextEditingController();
  final relationship = TextEditingController();
  final phone = TextEditingController();
  final notes = TextEditingController();
  final pickups = <_PickupFields>[];
  late Future<Student?> studentFuture;
  bool? allowUnaccompanied;
  bool? additionalPickups;
  bool confirmed = false;
  String studentName = '';
  String signerName = '';

  @override
  void initState() {
    super.initState();
    studentFuture = _load();
  }

  Future<Student?> _load() async {
    final repository = context.read<StudentRepository>();
    final user = context.read<SessionService>().currentUser;
    final student = await repository.getStudentById(
      academyId: widget.assignment.academyId,
      studentId: widget.assignment.studentId,
    );
    if (!mounted) {
      return student;
    }
    if (user == null ||
        student == null ||
        widget.assignment.requiredSignerRole != DocumentSignerRole.guardian ||
        widget.assignment.assignedSignerUserId != user.id ||
        !student.guardianIds.contains(user.id)) {
      throw StateError(
        'Este formulário deve ser preenchido pelo responsável vinculado.',
      );
    }
    studentName = student.fullName;
    signerName = user.name;
    final date = student.birthDate;
    birth.text = date == null
        ? ''
        : '${date.day.toString().padLeft(2, '0')}/'
              '${date.month.toString().padLeft(2, '0')}/${date.year}';
    final initial = widget.initialData;
    if (initial != null) {
      birth.text = initial['birthDate'] as String? ?? birth.text;
      relationship.text = initial['guardianRelationship'] as String? ?? '';
      phone.text = initial['guardianPhone'] as String? ?? '';
      notes.text = initial['notes'] as String? ?? '';
      allowUnaccompanied = initial['allowUnaccompanied'] as bool?;
      additionalPickups = initial['additionalPickups'] as bool?;
      if (pickups.isEmpty) {
        for (final raw in (initial['pickups'] as List<dynamic>? ?? [])) {
          final item = Map<String, dynamic>.from(raw as Map);
          pickups.add(
            _PickupFields(
              nameValue: item['name'] as String? ?? '',
              relationshipValue: item['relationship'] as String? ?? '',
              phoneValue: item['phone'] as String? ?? '',
            ),
          );
        }
      }
    }
    return student;
  }

  @override
  void dispose() {
    birth.dispose();
    relationship.dispose();
    phone.dispose();
    notes.dispose();
    for (final pickup in pickups) {
      pickup.dispose();
    }
    super.dispose();
  }

  String? _birthError(String text) {
    final match = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(text);
    if (match == null) {
      return 'Use dia/mês/ano.';
    }
    final day = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final year = int.parse(match[3]!);
    final date = DateTime(year, month, day);
    final now = DateTime.now();
    if (year < 1900 ||
        date.year != year ||
        date.month != month ||
        date.day != day ||
        date.isAfter(now)) {
      return 'Informe uma data válida.';
    }
    final age =
        now.year -
        year -
        ((now.month < month || (now.month == month && now.day < day)) ? 1 : 0);
    return age >= 18
        ? 'Este termo é destinado a alunos menores de 18 anos.'
        : null;
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    int maxLength = 150,
    bool isPhone = false,
    bool optional = false,
    bool multiline = false,
    bool isBirth = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        maxLength: maxLength,
        minLines: multiline ? 2 : 1,
        maxLines: multiline ? 4 : 1,
        keyboardType: isPhone
            ? TextInputType.phone
            : (multiline ? TextInputType.multiline : TextInputType.text),
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() => confirmed = false),
        validator: (raw) {
          final text = (raw ?? '').trim();
          if (text.isEmpty) {
            return optional ? null : 'Preencha este campo.';
          }
          if (isBirth) {
            return _birthError(text);
          }
          if (isPhone &&
              !RegExp(
                r'^\d{8,15}$',
              ).hasMatch(text.replaceAll(RegExp(r'\D'), ''))) {
            return 'Informe um telefone com DDD.';
          }
          return null;
        },
      ),
    );
  }

  Widget _choice(
    String label,
    bool? value,
    ValueChanged<bool?> onChanged, {
    String yes = 'Sim',
    String no = 'Não',
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DropdownButtonFormField<bool>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        items: [
          DropdownMenuItem(value: false, child: Text(no)),
          DropdownMenuItem(value: true, child: Text(yes)),
        ],
        onChanged: (selected) => setState(() {
          confirmed = false;
          onChanged(selected);
        }),
        validator: (selected) =>
            selected == null ? 'Escolha uma resposta.' : null,
      ),
    );
  }

  void _continue() {
    if (!(formKey.currentState?.validate() ?? false) || !confirmed) {
      return;
    }
    if (additionalPickups == true && pickups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Adicione uma pessoa autorizada.')),
      );
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'birthDate': birth.text.trim(),
      'guardianRelationship': relationship.text.trim(),
      'guardianPhone': phone.text.trim(),
      'allowUnaccompanied': allowUnaccompanied!,
      'additionalPickups': additionalPickups!,
      'pickups': additionalPickups == true
          ? pickups
                .map(
                  (person) => {
                    'name': person.name.text.trim(),
                    'relationship': person.relationship.text.trim(),
                    'phone': person.phone.text.trim(),
                  },
                )
                .toList()
          : <Map<String, String>>[],
      'notes': notes.text.trim(),
      'confirmed': true,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Responsabilidade por menor')),
      body: FutureBuilder<Student?>(
        future: studentFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || snapshot.data == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Não foi possível carregar o aluno ou confirmar o vínculo do responsável.',
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        studentFuture = _load();
                      }),
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              ),
            );
          }
          return Form(
            key: formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('Aluno: $studentName'),
                Text('Responsável assinante: $signerName'),
                const SizedBox(height: 12),
                const Text(
                  'Confira os dados e registre suas escolhas. Nenhuma '
                  'autorização vem marcada. O telefone do aluno não será '
                  'usado automaticamente como telefone do responsável.',
                ),
                const SizedBox(height: 16),
                _field(
                  birth,
                  'Nascimento do aluno (dia/mês/ano)',
                  isBirth: true,
                  maxLength: 10,
                ),
                _field(relationship, 'Seu vínculo com o aluno', maxLength: 80),
                _field(
                  phone,
                  'Telefone do responsável com DDD',
                  isPhone: true,
                  maxLength: 30,
                ),
                _choice(
                  'Saída desacompanhada',
                  allowUnaccompanied,
                  (value) => allowUnaccompanied = value,
                  yes: 'Autorizo',
                  no: 'Não autorizo',
                ),
                if (allowUnaccompanied == true)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text(
                      'A autorização vale para todos os dias em que o '
                      'aluno tiver aula, após o término da atividade, '
                      'observadas as condições registradas abaixo.',
                    ),
                  ),
                _choice(
                  'Outras pessoas autorizadas a buscar o aluno?',
                  additionalPickups,
                  (value) {
                    additionalPickups = value;
                    if (value == true && pickups.isEmpty) {
                      pickups.add(_PickupFields());
                    }
                  },
                ),
                const Text(
                  'O responsável assinante também poderá retirar o '
                  'aluno, observadas eventuais restrições de guarda ou retirada '
                  'comunicadas à academia.',
                ),
                if (additionalPickups == true) ...[
                  for (var index = 0; index < pickups.length; index++)
                    Card(
                      key: ObjectKey(pickups[index]),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            Text('Pessoa autorizada ${index + 1}'),
                            _field(pickups[index].name, 'Nome completo'),
                            _field(
                              pickups[index].relationship,
                              'Vínculo com o aluno',
                              maxLength: 80,
                            ),
                            _field(
                              pickups[index].phone,
                              'Telefone com DDD',
                              isPhone: true,
                              maxLength: 30,
                            ),
                            TextButton(
                              onPressed: () {
                                final removed = pickups[index];
                                setState(() {
                                  pickups.removeAt(index);
                                  confirmed = false;
                                });
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  removed.dispose();
                                });
                              },
                              child: const Text('Remover pessoa'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (pickups.length < 5)
                    TextButton.icon(
                      onPressed: () => setState(() {
                        pickups.add(_PickupFields());
                        confirmed = false;
                      }),
                      icon: const Icon(Icons.person_add),
                      label: const Text('Adicionar pessoa autorizada'),
                    ),
                ],
                const SizedBox(height: 16),
                _field(
                  notes,
                  'Restrições e observações (opcional)',
                  optional: true,
                  multiline: true,
                  maxLength: 1000,
                ),
                const Text(
                  'Revogações e alterações devem ser comunicadas pelos '
                  'canais oficiais e confirmadas antes da saída a que se referem. '
                  'Este formulário registra a situação nesta assinatura; '
                  'não altera automaticamente o cadastro.',
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: confirmed,
                  onChanged: (value) =>
                      setState(() => confirmed = value == true),
                  title: const Text(
                    'Declaro ser responsável legal pelo aluno e '
                    'confirmo as pessoas indicadas, a decisão sobre saída '
                    'desacompanhada e as condições informadas.',
                  ),
                ),
                FilledButton(
                  onPressed: confirmed ? _continue : null,
                  child: const Text('Conferi as escolhas e quero continuar'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PickupFields {
  final TextEditingController name;
  final TextEditingController relationship;
  final TextEditingController phone;

  _PickupFields({
    String nameValue = '',
    String relationshipValue = '',
    String phoneValue = '',
  }) : name = TextEditingController(text: nameValue),
       relationship = TextEditingController(text: relationshipValue),
       phone = TextEditingController(text: phoneValue);

  void dispose() {
    name.dispose();
    relationship.dispose();
    phone.dispose();
  }
}
