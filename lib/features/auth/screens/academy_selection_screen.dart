import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../repository/auth_repository.dart';
import '../models/academy_access.dart';
import '../services/session_service.dart';

class AcademySelectionScreen extends StatefulWidget {
  const AcademySelectionScreen({super.key});
  @override
  State<AcademySelectionScreen> createState() => _AcademySelectionScreenState();
}

class _AcademySelectionScreenState extends State<AcademySelectionScreen> {
  bool loading = false;
  String? error;

  Future<void> choose(String id) async {
    final repository = context.read<AuthRepository>();
    final session = context.read<SessionService>();
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final user = await repository.enterAcademy(id);
      if (!mounted) {
        return;
      }
      if (user == null) {
        throw StateError('Sua sessão expirou. Saia e entre novamente.');
      }
      session.startSession(user, academies: repository.availableAcademies);
    } on AcademySelectionRequired catch (choice) {
      if (mounted) {
        session.requireAcademySelection(choice.academies);
        setState(() {
          loading = false;
          error = 'Confira seus vínculos atuais.';
        });
      }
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
    final session = context.watch<SessionService>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Escolha sua academia'),
        actions: [
          TextButton(
            onPressed: loading
                ? null
                : () async {
                    final repository = context.read<AuthRepository>();
                    await repository.logout();
                    session.endSession();
                  },
            child: const Text('Sair'),
          ),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    const Text('Academias vinculadas à sua conta'),
                    const SizedBox(height: 16),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: SelectableText(error!),
                      ),
                    for (final academy in session.academies)
                      Card(
                        child: ListTile(
                          title: Text(academy.name),
                          leading: const Icon(Icons.sports_martial_arts),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => choose(academy.id),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
