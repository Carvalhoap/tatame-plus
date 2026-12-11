import 'package:flutter/material.dart';

class EnrollmentContractSummary extends StatelessWidget {
  final Map<String, dynamic> data;
  const EnrollmentContractSummary({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    String date(Object? value) =>
        value.toString().split('-').reversed.join('/');
    String money(Object? value) =>
        'R\$ ${((value as num) / 100).toStringAsFixed(2).replaceAll('.', ',')}';
    const methods = {
      'pix': 'Pix',
      'cash': 'Dinheiro',
      'card': 'Cartão',
      'bankTransfer': 'Transferência bancária',
      'other': 'Outro meio acordado',
    };
    final annual = data['plan'] == 'annual';
    final dates = List<String>.from(data['dueDates'] as List);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Confira os dados da contratação',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Text('Aluno: ${data['studentName']}'),
            Text('Nascimento: ${date(data['studentBirthDate'])}'),
            Text('Contratante: ${data['signerName']}'),
            Text('Vínculo: ${data['signerRelationship']}'),
            Text('Telefone: ${data['signerPhone']}'),
            const SizedBox(height: 12),
            Text(
              'Plano: ${annual ? 'ANUAL' : 'MENSAL'}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text('Início: ${date(data['startDate'])}'),
            Text(
              'Vencimento: dia ${data['dueDay']} '
              '(último dia quando inexistente no mês)',
            ),
            Text('Pagamento: ${methods[data['paymentMethod']]}'),
            if (annual) ...[
              Text('12 parcelas de ${money(data['installmentCents'])}'),
              Text('Total: ${money(data['totalCents'])}'),
              Text(
                'Vigência de 12 meses, até a véspera de '
                '${date(data['endDateExclusive'])}.',
              ),
              const Text(
                'Multa de 10% sobre o período restante, '
                'conforme condições e exceções do contrato.',
              ),
              for (var i = 0; i < dates.length; i++)
                Text(
                  'Parcela ${i + 1}: ${date(dates[i])} - '
                  '${money(data['installmentCents'])}',
                ),
            ] else ...[
              Text('Mensalidade: ${money(data['installmentCents'])}'),
              Text('Primeiro vencimento: ${date(dates.first)}'),
              const Text(
                'Sem fidelidade anual. Cancelamento ao fim '
                'do período pago, sem multa rescisória.',
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Sem taxa adicional de matrícula. '
              'O primeiro pagamento é a primeira mensalidade ou parcela.',
            ),
            const Text(
              'Se algum dado estiver incorreto, solicite '
              'à administração uma nova atribuição antes de assinar.',
            ),
          ],
        ),
      ),
    );
  }
}
