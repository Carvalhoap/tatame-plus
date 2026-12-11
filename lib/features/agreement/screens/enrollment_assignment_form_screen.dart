import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../finance/models/financial_profile.dart';
import '../../finance/models/finance_enums.dart';
import '../../finance/repository/finance_repository.dart';
import '../../student/models/student.dart';

class EnrollmentAssignmentFormScreen extends StatefulWidget {
  final Student student;
  final String signerName;
  final bool guardian;
  const EnrollmentAssignmentFormScreen({
    super.key,
    required this.student,
    required this.signerName,
    required this.guardian,
  });

  @override
  State<EnrollmentAssignmentFormScreen> createState() =>
      _EnrollmentAssignmentFormScreenState();
}

class _EnrollmentAssignmentFormScreenState
    extends State<EnrollmentAssignmentFormScreen> {
  final formKey = GlobalKey<FormState>();
  final phone = TextEditingController();
  final relationship = TextEditingController();
  String? plan;
  String? payment;
  DateTime start = DateTime.now();
  bool confirmed = false;
  late Future<FinancialProfile?> profile;

  @override
  void initState() {
    super.initState();
    if (!widget.guardian) {
      phone.text = widget.student.phone ?? '';
    }
    profile = context.read<FinanceRepository>().getFinancialProfile(
      academyId: widget.student.academyId,
      studentId: widget.student.id,
    );
  }

  @override
  void dispose() {
    phone.dispose();
    relationship.dispose();
    super.dispose();
  }

  String get date =>
      '${start.year.toString().padLeft(4, '0')}-'
      '${start.month.toString().padLeft(2, '0')}-'
      '${start.day.toString().padLeft(2, '0')}';

  Future<void> selectDate() async {
    final result = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (!mounted || result == null) {
      return;
    }
    setState(() {
      start = result;
      confirmed = false;
    });
  }

  void submit() {
    if (!formKey.currentState!.validate() || !confirmed) {
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'plan': plan,
      'startDate': date,
      'paymentMethod': payment,
      'signerPhone': phone.text.trim(),
      'signerRelationship': widget.guardian
          ? relationship.text.trim()
          : 'Próprio aluno',
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Preparar contrato de matrícula')),
      body: FutureBuilder<FinancialProfile?>(
        future: profile,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Não foi possível consultar o cadastro financeiro.',
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        profile = context
                            .read<FinanceRepository>()
                            .getFinancialProfile(
                              academyId: widget.student.academyId,
                              studentId: widget.student.id,
                            );
                      }),
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              ),
            );
          }
          final current = snapshot.data;
          final expected = plan == 'annual' ? 14990 : 16990;
          return Form(
            key: formKey,
            onChanged: () {
              if (confirmed) {
                setState(() => confirmed = false);
              }
            },
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text('Aluno: ${widget.student.fullName}'),
                Text('Contratante: ${widget.signerName}'),
                const SizedBox(height: 12),
                const Text(
                  'As condições abaixo serão congeladas na atribuição. '
                  'Este formulário não altera cobranças ou o perfil financeiro.',
                ),
                if (current != null)
                  Text(
                    'Cadastro financeiro atual: '
                    'R\$ ${(current.monthlyFeeCents / 100).toStringAsFixed(2)}; '
                    'vencimento dia ${current.dueDay}.',
                  ),
                if (current == null)
                  const Text(
                    'Aluno sem perfil financeiro. O contrato '
                    'não criará cobranças automaticamente.',
                  ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(
                    labelText: 'Plano contratado',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'monthly',
                      child: Text('Mensal - R\$ 169,90'),
                    ),
                    DropdownMenuItem(
                      value: 'annual',
                      child: Text('Anual - 12 × R\$ 149,90'),
                    ),
                  ],
                  onChanged: (v) => setState(() {
                    plan = v;
                    confirmed = false;
                  }),
                  validator: (v) => v == null ? 'Selecione o plano.' : null,
                ),
                if (plan == 'annual')
                  const Text(
                    'Prazo: 12 meses. Total: R\$ 1.798,80. '
                    'Multa de 10% sobre o período restante, '
                    'conforme condições e exceções do contrato.',
                  ),
                if (plan == 'monthly')
                  const Text(
                    'Sem fidelidade anual. Cancelamento ao fim '
                    'do período pago sem multa rescisória.',
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Data da matrícula e início do contrato'),
                  subtitle: Text(date.split('-').reversed.join('/')),
                  trailing: const Icon(Icons.calendar_month),
                  onTap: selectDate,
                ),
                Text(
                  'Primeiro vencimento nessa data. Próximos vencimentos '
                  'no dia ${start.day}, ou no último dia do mês.',
                ),
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(
                    labelText: 'Forma de pagamento',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'pix', child: Text('Pix')),
                    DropdownMenuItem(value: 'cash', child: Text('Dinheiro')),
                    DropdownMenuItem(value: 'card', child: Text('Cartão')),
                    DropdownMenuItem(
                      value: 'bankTransfer',
                      child: Text('Transferência'),
                    ),
                    DropdownMenuItem(
                      value: 'other',
                      child: Text('Outro meio acordado'),
                    ),
                  ],
                  onChanged: (v) => setState(() {
                    payment = v;
                    confirmed = false;
                  }),
                  validator: (v) => v == null ? 'Selecione o pagamento.' : null,
                ),
                TextFormField(
                  controller: phone,
                  maxLength: 30,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Telefone do contratante',
                  ),
                  validator: (v) {
                    final digits = (v ?? '').replaceAll(RegExp(r'\D'), '');
                    return digits.length < 8 || digits.length > 15
                        ? 'Informe um telefone válido.'
                        : null;
                  },
                ),
                if (widget.guardian)
                  TextFormField(
                    controller: relationship,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: 'Vínculo do responsável',
                    ),
                    validator: (v) => (v ?? '').trim().isEmpty
                        ? 'Informe o vínculo com o aluno.'
                        : null,
                  ),
                if (current != null &&
                    plan != null &&
                    (current.monthlyFeeCents != expected ||
                        current.dueDay != start.day ||
                        current.billingMode != BillingMode.monthlyFee ||
                        !current.isActive))
                  const Text(
                    'ATENÇÃO: o perfil financeiro difere do contrato. '
                    'Revise-o separadamente antes de gerar cobranças.',
                  ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  value: confirmed,
                  contentPadding: EdgeInsets.zero,
                  onChanged: (v) => setState(() => confirmed = v == true),
                  title: const Text(
                    'Conferi com o contratante o plano, '
                    'os valores, a matrícula, o vencimento e o pagamento. '
                    'Estou ciente de que o perfil financeiro não será alterado.',
                  ),
                ),
                FilledButton(
                  onPressed: confirmed ? submit : null,
                  child: const Text('Usar estas condições'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
