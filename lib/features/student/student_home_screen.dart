import 'widgets/annual_attendance_flag.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_drawer.dart';
import '../../core/widgets/graduation_belt_widget.dart';
import '../graduation/models/belt_color.dart';
import '../mascot/data/mascot_mock.dart';
import '../auth/services/session_service.dart';
import '../graduation/models/graduation_program.dart';
import '../graduation/models/graduation_stage.dart';
import '../graduation/screens/student_graduation_history_screen.dart';
import '../graduation/models/student_graduation_progress.dart';
import '../graduation/models/stripe_progress.dart';
import '../graduation/repository/graduation_program_repository.dart';
import '../graduation/repository/student_graduation_progress_repository.dart';
import '../academy/repository/academy_repository.dart';
import '../attendance/repository/attendance_repository.dart';
import '../finance/models/billing_cycle.dart';
import '../finance/models/check_in_provider.dart';
import '../finance/models/finance_enums.dart';
import '../finance/models/finance_period.dart';
import '../finance/models/financial_profile.dart';
import '../finance/repository/finance_repository.dart';
import '../finance/screens/student_finance_screen.dart';
import '../classroom/repository/classroom_repository.dart';
import 'models/student.dart';
import 'repository/student_repository.dart';
import '../mascot/widgets/mascot_card.dart';
import 'data/student_mock.dart';
import 'screens/student_qr_scanner_screen.dart';
import 'widgets/belt_journey_card.dart';
import 'widgets/graduation_card.dart';

class StudentHomeScreen extends StatefulWidget {
  final Student? selectedStudent;
  final bool guardianView;

  const StudentHomeScreen({
    super.key,
    this.selectedStudent,
    this.guardianView = false,
  });

  @override
  State<StudentHomeScreen> createState() => _StudentHomeScreenState();
}

class _StudentHomeScreenState extends State<StudentHomeScreen> {
  bool isLoading = true;
  String? errorMessage;
  Student? loadedStudent;
  StudentGraduationProgress? graduationProgress;
  GraduationProgram? graduationProgram;
  int monthlyTrainings = 0;
  int currentStreak = 0;
  int trainingsInCurrentGraduation = 0;
  String nextTrainingText = 'Nenhum treino agendado';
  String nextTeacherName = '';
  BillingCycle? currentBillingCycle;
  FinancialProfile? currentFinancialProfile;
  CheckInProvider? currentCheckInProvider;
  int currentPeriodCheckIns = 0;
  String academyName = '';

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) => loadStudent());
  }

  Future<void> loadStudent() async {
    final currentUser = context.read<SessionService>().currentUser;

    if (currentUser == null) {
      setState(() {
        isLoading = false;
        errorMessage = 'Sessão não encontrada.';
      });

      return;
    }

    try {
      final studentRepository = context.read<StudentRepository>();

      final graduationProgressRepository = context
          .read<StudentGraduationProgressRepository>();

      final graduationProgramRepository = context
          .read<GraduationProgramRepository>();

      final attendanceRepository = context.read<AttendanceRepository>();

      final classroomRepository = context.read<ClassroomRepository>();

      final financeRepository = context.read<FinanceRepository>();

      final academyRepository = context.read<AcademyRepository>();

      final student =
          widget.selectedStudent ??
          await studentRepository.getStudentByUserId(
            academyId: currentUser.academyId,
            userId: currentUser.id,
          );

      StudentGraduationProgress? progress;
      GraduationProgram? program;

      int loadedMonthlyTrainings = 0;
      int loadedCurrentStreak = 0;
      int loadedTrainingsInCurrentGraduation = 0;
      String loadedNextTrainingText = 'Nenhum treino agendado';
      String loadedNextTeacherName = '';
      BillingCycle? loadedBillingCycle;
      FinancialProfile? loadedFinancialProfile;
      CheckInProvider? loadedCheckInProvider;
      int loadedCurrentPeriodCheckIns = 0;

      var loadedAcademyName = currentUser.academyId
          .split('-')
          .where((part) => part.isNotEmpty)
          .map(
            (part) =>
                '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}',
          )
          .join(' ');

      try {
        final academy = await academyRepository.getAcademyById(
          academyId: currentUser.academyId,
        );

        final registeredName = academy?.name.trim() ?? '';

        if (registeredName.isNotEmpty) {
          loadedAcademyName = registeredName;
        }
      } catch (_) {
        // O nome derivado do ID mantém a identificação disponível.
      }

      if (student != null) {
        final now = DateTime.now();

        loadedFinancialProfile = await financeRepository.getFinancialProfile(
          academyId: currentUser.academyId,
          studentId: student.id,
        );

        final financePeriod = FinancePeriod.containing(now);

        if (loadedFinancialProfile?.billingMode == BillingMode.gympass) {
          final periodAttendances = await attendanceRepository
              .getAttendancesByStudent(
                academyId: currentUser.academyId,
                studentId: student.id,
                start: financePeriod.start,
                end: financePeriod.endExclusive,
              );

          loadedCurrentPeriodCheckIns = periodAttendances
              .where((attendance) => attendance.isValid)
              .length;

          final providers = await financeRepository.getCheckInProviders(
            academyId: currentUser.academyId,
          );

          final providerId = loadedFinancialProfile?.effectiveCheckInProviderId;

          for (final provider in providers) {
            if (provider.id == providerId) {
              loadedCheckInProvider = provider;
              break;
            }
          }
        }

        final billingCycles = await financeRepository.getBillingCycles(
          academyId: currentUser.academyId,
          period: financePeriod,
          studentId: student.id,
        );

        if (billingCycles.isNotEmpty) {
          loadedBillingCycle = billingCycles.first;
        }

        final monthStart = DateTime(now.year, now.month, 1);

        final nextMonthStart = DateTime(now.year, now.month + 1, 1);

        final monthlyAttendances = await attendanceRepository
            .getAttendancesByStudent(
              academyId: currentUser.academyId,
              studentId: student.id,
              start: monthStart,
              end: nextMonthStart,
            );

        loadedMonthlyTrainings = monthlyAttendances.length;

        final allClassrooms = await classroomRepository.getClassrooms(
          academyId: currentUser.academyId,
          includeInactive: false,
        );

        final studentClassrooms = allClassrooms
            .where((classroom) => student.classroomIds.contains(classroom.id))
            .toList();

        DateTime? nextTrainingDateTime;

        for (final classroom in studentClassrooms) {
          for (final schedule in classroom.schedules) {
            if (!schedule.isActive) {
              continue;
            }

            final parts = schedule.startTime.split(':');

            if (parts.length < 2) {
              continue;
            }

            final hour = int.tryParse(parts[0]);
            final minute = int.tryParse(parts[1]);

            if (hour == null || minute == null) {
              continue;
            }

            var daysUntil = (schedule.dayOfWeek - now.weekday + 7) % 7;

            var candidateDate = now.add(Duration(days: daysUntil));

            var candidate = DateTime(
              candidateDate.year,
              candidateDate.month,
              candidateDate.day,
              hour,
              minute,
            );

            if (!candidate.isAfter(now)) {
              daysUntil += 7;

              candidateDate = now.add(Duration(days: daysUntil));

              candidate = DateTime(
                candidateDate.year,
                candidateDate.month,
                candidateDate.day,
                hour,
                minute,
              );
            }

            if (nextTrainingDateTime == null ||
                candidate.isBefore(nextTrainingDateTime)) {
              nextTrainingDateTime = candidate;
            }
          }
        }

        final nextTraining = nextTrainingDateTime;

        if (nextTraining != null) {
          final hour = nextTraining.hour.toString().padLeft(2, '0');
          final minute = nextTraining.minute.toString().padLeft(2, '0');

          final today = DateTime(now.year, now.month, now.day);

          final tomorrow = today.add(const Duration(days: 1));

          final trainingDay = DateTime(
            nextTraining.year,
            nextTraining.month,
            nextTraining.day,
          );

          String dayLabel;

          if (trainingDay == today) {
            dayLabel = 'Hoje';
          } else if (trainingDay == tomorrow) {
            dayLabel = 'Amanhã';
          } else {
            const weekdayNames = [
              'Segunda',
              'Terça',
              'Quarta',
              'Quinta',
              'Sexta',
              'Sábado',
              'Domingo',
            ];

            dayLabel = weekdayNames[nextTraining.weekday - 1];
          }

          loadedNextTrainingText = '$dayLabel • $hour:$minute';
        }

        final streakStart = now.subtract(const Duration(days: 90));

        final streakAttendances = await attendanceRepository
            .getAttendancesByStudent(
              academyId: currentUser.academyId,
              studentId: student.id,
              start: streakStart,
              end: now.add(const Duration(days: 1)),
            );

        final attendanceDates = streakAttendances
            .where((attendance) => attendance.isValid)
            .map(
              (attendance) => DateTime(
                attendance.dateTime.year,
                attendance.dateTime.month,
                attendance.dateTime.day,
              ),
            )
            .toSet();

        final expectedTrainings = <DateTime>[];

        for (final classroom in studentClassrooms) {
          for (final schedule in classroom.schedules) {
            if (!schedule.isActive) {
              continue;
            }

            for (
              var date = DateTime(
                streakStart.year,
                streakStart.month,
                streakStart.day,
              );
              !date.isAfter(now);
              date = date.add(const Duration(days: 1))
            ) {
              if (date.weekday != schedule.dayOfWeek) {
                continue;
              }

              final parts = schedule.startTime.split(':');

              if (parts.length < 2) {
                continue;
              }

              final hour = int.tryParse(parts[0]);
              final minute = int.tryParse(parts[1]);

              if (hour == null || minute == null) {
                continue;
              }

              final scheduledDateTime = DateTime(
                date.year,
                date.month,
                date.day,
                hour,
                minute,
              );

              if (scheduledDateTime.isAfter(now)) {
                continue;
              }

              expectedTrainings.add(scheduledDateTime);
            }
          }
        }

        for (final attendanceDay in attendanceDates) {
          if (attendanceDay.isBefore(streakStart)) {
            continue;
          }

          if (attendanceDay.isAfter(now)) {
            continue;
          }

          expectedTrainings.add(attendanceDay);
        }

        expectedTrainings.sort((a, b) => b.compareTo(a));
        final seenDays = <String>{};

        for (final expectedTraining in expectedTrainings) {
          final dayKey =
              '${expectedTraining.year}-'
              '${expectedTraining.month}-'
              '${expectedTraining.day}';

          if (!seenDays.add(dayKey)) {
            continue;
          }

          final trainingDay = DateTime(
            expectedTraining.year,
            expectedTraining.month,
            expectedTraining.day,
          );

          if (attendanceDates.contains(trainingDay)) {
            loadedCurrentStreak++;
          } else {
            break;
          }
        }

        progress = await graduationProgressRepository.getByStudent(
          academyId: currentUser.academyId,
          studentId: student.id,
        );

        if (progress != null) {
          final graduationAttendances = await attendanceRepository
              .getAttendancesByStudent(
                academyId: currentUser.academyId,
                studentId: student.id,
                start: progress.stageStartedAt,
                end: DateTime.now().add(const Duration(days: 1)),
              );

          loadedTrainingsInCurrentGraduation = graduationAttendances.length;
        }

        final programId =
            progress?.graduationProgramId ?? student.graduationProgramId;

        if (programId != null && programId.isNotEmpty) {
          program = await graduationProgramRepository.getProgramById(
            academyId: currentUser.academyId,
            programId: programId,
          );
        }
      }

      if (!mounted) {
        return;
      }

      setState(() {
        loadedStudent = student;
        monthlyTrainings = loadedMonthlyTrainings;
        currentStreak = loadedCurrentStreak;
        trainingsInCurrentGraduation = loadedTrainingsInCurrentGraduation;
        nextTrainingText = loadedNextTrainingText;
        nextTeacherName = loadedNextTeacherName;
        graduationProgress = progress;
        graduationProgram = program;
        currentBillingCycle = loadedBillingCycle;
        currentFinancialProfile = loadedFinancialProfile;
        currentCheckInProvider = loadedCheckInProvider;
        currentPeriodCheckIns = loadedCurrentPeriodCheckIns;
        academyName = loadedAcademyName;
        isLoading = false;

        if (student == null) {
          errorMessage =
              'Nenhum cadastro de aluno está vinculado a este usuário.';
        }
      });
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        isLoading = false;
        errorMessage = 'Não foi possível carregar seus dados: $error';
      });
    }
  }

  Future<void> _openFinance(Student student) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => StudentFinanceScreen(student: student)),
    );

    if (!mounted) {
      return;
    }

    await loadStudent();
  }

  Widget _buildFinancialStatusCard(Student student) {
    final profile = currentFinancialProfile;
    final cycle = currentBillingCycle;

    if (profile == null || !profile.isActive) {
      return const SizedBox.shrink();
    }

    late final Color backgroundColor;
    late final Color foregroundColor;
    late final Color borderColor;
    late final IconData icon;
    late final String title;
    late final String subtitle;

    if (profile.billingMode == BillingMode.exempt) {
      backgroundColor = Colors.green.shade50;
      foregroundColor = Colors.green.shade800;
      borderColor = Colors.green.shade300;
      icon = Icons.verified_rounded;
      title = 'Situação financeira regular';
      subtitle = 'Aluno isento de mensalidade.';
    } else if (profile.billingMode == BillingMode.gympass) {
      final providerName = currentCheckInProvider?.name ?? 'Convênio';

      final configuredLimit = currentCheckInProvider?.monthlyLimit ?? 12;

      final limit = configuredLimit > 0 ? configuredLimit : 12;

      final remaining = currentPeriodCheckIns < limit
          ? limit - currentPeriodCheckIns
          : 0;

      if (remaining == 0) {
        backgroundColor = Colors.green.shade50;
        foregroundColor = Colors.green.shade800;
        borderColor = Colors.green.shade300;
        icon = Icons.verified_rounded;
        title = 'Meta de check-ins concluída';
        subtitle =
            '$providerName: $currentPeriodCheckIns de '
            '$limit check-ins no período.';
      } else {
        backgroundColor = Colors.blue.shade50;
        foregroundColor = Colors.blue.shade800;
        borderColor = Colors.blue.shade300;
        icon = Icons.qr_code_rounded;
        title =
            '$providerName: $currentPeriodCheckIns de '
            '$limit check-ins';
        subtitle =
            'Faltam $remaining check-ins até '
            '${_formatDate(FinancePeriod.containing(DateTime.now()).displayEnd)}.';
      }
    } else if (cycle == null) {
      backgroundColor = Colors.amber.shade50;
      foregroundColor = Colors.orange.shade900;
      borderColor = Colors.amber.shade400;
      icon = Icons.info_outline_rounded;
      title = 'Mensalidade não lançada';
      subtitle = 'A cobrança deste período ainda não está disponível.';
    } else {
      switch (cycle.status) {
        case BillingStatus.overdue:
          backgroundColor = Colors.red.shade50;
          foregroundColor = Colors.red.shade800;
          borderColor = Colors.red.shade300;
          icon = Icons.warning_amber_rounded;
          title = 'Mensalidade vencida';
          subtitle =
              'Venceu em ${_formatDate(cycle.dueDate)}. '
              'Toque para regularizar.';

        case BillingStatus.underReview:
          backgroundColor = Colors.amber.shade50;
          foregroundColor = Colors.orange.shade900;
          borderColor = Colors.amber.shade400;
          icon = Icons.hourglass_top_rounded;
          title = 'Comprovante em análise';
          subtitle =
              'Seu comprovante foi enviado e aguarda '
              'a validação da academia.';

        case BillingStatus.pending:
          backgroundColor = Colors.green.shade50;
          foregroundColor = Colors.green.shade800;
          borderColor = Colors.green.shade300;
          icon = Icons.verified_rounded;
          title = 'Mensalidade em dia';
          subtitle = 'Próximo vencimento: ${_formatDate(cycle.dueDate)}.';

        case BillingStatus.paid:
          backgroundColor = Colors.green.shade50;
          foregroundColor = Colors.green.shade800;
          borderColor = Colors.green.shade300;
          icon = Icons.verified_rounded;
          title = 'Mensalidade em dia';
          subtitle = 'Pagamento confirmado para este período.';

        case BillingStatus.waived:
          backgroundColor = Colors.green.shade50;
          foregroundColor = Colors.green.shade800;
          borderColor = Colors.green.shade300;
          icon = Icons.verified_rounded;
          title = 'Mensalidade em dia';
          subtitle = 'Situação financeira regular neste período.';
      }
    }

    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => _openFinance(student),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: borderColor),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(icon, color: foregroundColor, size: 32),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: foregroundColor,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: foregroundColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: foregroundColor),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');

    return '$day/$month/${date.year}';
  }

  String get _timeGreeting {
    final hour = DateTime.now().hour;

    if (hour < 12) {
      return 'Bom dia';
    }

    if (hour < 18) {
      return 'Boa tarde';
    }

    return 'Boa noite';
  }

  GraduationStage? get currentGraduationStage {
    final progress = graduationProgress;
    final program = graduationProgram;

    if (progress == null || program == null) {
      return null;
    }

    for (final stage in program.stages) {
      if (stage.id == progress.currentStageId) {
        return stage;
      }
    }

    return null;
  }

  BeltColor _beltColorFromName(String beltName) {
    switch (beltName.trim().toLowerCase()) {
      case 'branca':
        return BeltColor.white;

      case 'cinza e branca':
        return BeltColor.greyWhite;

      case 'cinza':
        return BeltColor.grey;

      case 'cinza e preta':
        return BeltColor.greyBlack;

      case 'amarela e branca':
        return BeltColor.yellowWhite;

      case 'amarela':
        return BeltColor.yellow;

      case 'amarela e preta':
        return BeltColor.yellowBlack;

      case 'laranja e branca':
        return BeltColor.orangeWhite;

      case 'laranja':
        return BeltColor.orange;

      case 'laranja e preta':
        return BeltColor.orangeBlack;

      case 'verde e branca':
        return BeltColor.greenWhite;

      case 'verde':
        return BeltColor.green;

      case 'verde e preta':
        return BeltColor.greenBlack;

      case 'azul':
        return BeltColor.blue;

      case 'roxa':
        return BeltColor.purple;

      case 'marrom':
        return BeltColor.brown;

      case 'preta':
        return BeltColor.black;

      default:
        return BeltColor.white;
    }
  }

  List<StripeProgress> get currentStageStripes {
    final stage = currentGraduationStage;

    if (stage == null) {
      return const [];
    }

    final degreeName = stage.degreeName;

    if (degreeName == null || degreeName.isEmpty) {
      return const [];
    }

    final match = RegExp(r'\d+').firstMatch(degreeName);

    final earned = match == null ? 0 : int.tryParse(match.group(0) ?? '') ?? 0;

    if (earned <= 0) {
      return const [];
    }

    final stripeColor = switch (stage.stripeColor?.trim().toLowerCase()) {
      'vermelha' || 'vermelho' => StripeColor.red,
      'preta' || 'preto' => StripeColor.black,
      _ => StripeColor.white,
    };

    return [StripeProgress(color: stripeColor, earned: earned, total: 4)];
  }

  String get _nextGraduationStageName {
    final currentStage = currentGraduationStage;
    final program = graduationProgram;

    if (currentStage == null || program == null) {
      return 'Graduação ainda não definida';
    }

    final nextStageId = currentStage.nextStageId;

    if (nextStageId == null || nextStageId.isEmpty) {
      return 'Graduação máxima alcançada';
    }

    for (final stage in program.stages) {
      if (stage.id == nextStageId) {
        return stage.name;
      }
    }

    return 'Próxima graduação não encontrada';
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return Scaffold(
        backgroundColor: AppColors.background,
        drawer: widget.guardianView ? null : const AppDrawer(),
        appBar: AppBar(
          title: const Text('Minha Jornada'),
          backgroundColor: AppColors.background,
          foregroundColor: AppColors.brandPrimary,
          elevation: 0,
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (errorMessage != null || loadedStudent == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        drawer: widget.guardianView ? null : const AppDrawer(),
        appBar: AppBar(
          title: const Text('Minha Jornada'),
          backgroundColor: AppColors.background,
          foregroundColor: AppColors.brandPrimary,
          elevation: 0,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              errorMessage ?? 'Cadastro de aluno não encontrado.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, color: AppColors.grey),
            ),
          ),
        ),
      );
    }

    final student = loadedStudent!;
    const dashboard = mockStudentDashboardData;

    final currentBeltName = currentGraduationStage?.beltName
        .trim()
        .toLowerCase();

    final mascot = mascots.firstWhere((item) {
      if (currentBeltName == null || currentBeltName.isEmpty) {
        return false;
      }

      if (currentBeltName.contains('cinza')) {
        return item.name == 'Esquilo';
      }

      if (currentBeltName.contains('amarela')) {
        return item.name == 'Guepardo';
      }

      if (currentBeltName.contains('laranja')) {
        return item.name == 'Raposa';
      }

      if (currentBeltName.contains('verde')) {
        return item.name == 'Lobo';
      }

      return item.belt.toLowerCase().contains(currentBeltName) ||
          currentBeltName.contains(item.belt.toLowerCase());
    }, orElse: () => mascots.first);

    return Scaffold(
      backgroundColor: AppColors.background,
      drawer: widget.guardianView ? null : const AppDrawer(),
      appBar: AppBar(
        title: const Text('Minha Jornada'),
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.brandPrimary,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnnualAttendanceFlag(
              academyId: student.academyId,
              studentId: student.id,
            ),
            Text(
              '$_timeGreeting, ${student.fullName} 👋',
              style: const TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.bold,
                color: AppColors.brandPrimary,
              ),
            ),
            const SizedBox(height: 12),
            if (academyName.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 13,
                ),
                decoration: BoxDecoration(
                  color: AppColors.brandGold.withValues(alpha: 0.10),
                  border: Border.all(
                    color: AppColors.brandGold.withValues(alpha: 0.65),
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.location_on_outlined,
                      color: AppColors.brandRed,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'SUA ACADEMIA',
                            style: TextStyle(
                              color: AppColors.brandGold,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            academyName,
                            style: const TextStyle(
                              color: AppColors.brandPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            const Text(
              'Cada treino aproxima você da sua próxima evolução.',
              style: TextStyle(fontSize: 18, color: AppColors.grey),
            ),
            const SizedBox(height: 22),
            if (currentFinancialProfile?.isActive == true) ...[
              _buildFinancialStatusCard(student),
              const SizedBox(height: 16),
            ],
            SizedBox(
              width: double.infinity,
              height: 58,
              child: ElevatedButton.icon(
                onPressed: () async {
                  final checkInConfirmed = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StudentQrScannerScreen(
                        student: widget.guardianView ? student : null,
                      ),
                    ),
                  );

                  if (checkInConfirmed == true && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Presença registrada com sucesso! +1 treino.',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text(
                  'Registrar presença',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.gracieRed,
                  foregroundColor: AppColors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: OutlinedButton.icon(
                onPressed: () => _openFinance(student),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text(
                  'Pagamentos e comprovantes',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.brandPrimary,
                  side: const BorderSide(color: AppColors.brandPrimary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            MascotCard(mascot: mascot),
            const SizedBox(height: 24),
            const BeltJourneyCard(),
            const SizedBox(height: 18),
            const Text(
              'Minha graduação',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: AppColors.brandPrimary,
              ),
            ),
            const SizedBox(height: 12),
            if (graduationProgress != null &&
                graduationProgram != null &&
                currentGraduationStage != null) ...[
              GraduationBeltWidget(
                beltColor: _beltColorFromName(currentGraduationStage!.beltName),
                stripes: currentStageStripes,
              ),
              const SizedBox(height: 10),
              Text(
                currentGraduationStage!.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.brandPrimary,
                ),
              ),
              const SizedBox(height: 18),
              GraduationCard(
                progress: graduationProgress!,
                program: graduationProgram!,
              ),
            ] else
              const _SimpleCard(
                title: 'Graduação',
                text: 'Graduação ainda não definida.',
              ),
            const SizedBox(height: 18),
            InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => StudentGraduationHistoryScreen(
                      student: student,
                      currentProgress: graduationProgress,
                      currentStageName: currentGraduationStage?.name,
                    ),
                  ),
                );
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: _cardDecoration(),
                child: const Row(
                  children: [
                    Icon(
                      Icons.history_edu,
                      color: AppColors.brandPrimary,
                      size: 30,
                    ),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Histórico de graduações',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: AppColors.brandPrimary,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Veja sua evolução no Jiu-Jitsu',
                            style: TextStyle(fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: AppColors.brandPrimary),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            _InfoCard(
              title: 'Meta do mês',
              subtitle: '$monthlyTrainings / ${dashboard.monthlyGoal} treinos',
              progress: dashboard.monthlyGoal == 0
                  ? 0
                  : (monthlyTrainings / dashboard.monthlyGoal).clamp(0.0, 1.0),
              color: AppColors.brandPrimary,
            ),
            const SizedBox(height: 18),
            _SimpleCard(
              title: 'Próxima conquista',
              text: _nextGraduationStageName,
            ),
            const SizedBox(height: 18),
            _SimpleCard(
              title: '🔥 Sequência atual',
              text: '$currentStreak treinos consecutivos',
            ),
            const SizedBox(height: 18),
            _SimpleCard(
              title: 'Próximo treino',
              text: nextTeacherName.isEmpty
                  ? nextTrainingText
                  : '$nextTrainingText\n$nextTeacherName',
            ),
            const SizedBox(height: 18),
            _SimpleCard(
              title: '🥋 Treinos na graduação atual',
              text: '$trainingsInCurrentGraduation treinos',
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final double progress;
  final Color color;

  const _InfoCard({
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: _cardTitleStyle()),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: progress,
            minHeight: 12,
            borderRadius: BorderRadius.circular(20),
            backgroundColor: Colors.black12,
            color: color,
          ),
          const SizedBox(height: 10),
          Text(subtitle, style: const TextStyle(fontSize: 16)),
        ],
      ),
    );
  }
}

class _SimpleCard extends StatelessWidget {
  final String title;
  final String text;

  const _SimpleCard({required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: _cardTitleStyle()),
          const SizedBox(height: 10),
          Text(text, style: const TextStyle(fontSize: 17, height: 1.4)),
        ],
      ),
    );
  }
}

BoxDecoration _cardDecoration() {
  return BoxDecoration(
    color: AppColors.white,
    borderRadius: BorderRadius.circular(22),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.08),
        blurRadius: 12,
        offset: const Offset(0, 6),
      ),
    ],
  );
}

TextStyle _cardTitleStyle() {
  return const TextStyle(
    fontSize: 21,
    fontWeight: FontWeight.bold,
    color: AppColors.brandPrimary,
  );
}
