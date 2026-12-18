import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/theme/app_theme.dart';
import '../models/notification_preferences.dart';
import '../services/auth_service.dart';
import '../services/notification_schedule_service.dart';
import '../widgets/lightyear_orbit.dart';
import 'login_screen.dart';
import 'usage_screen.dart';

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key});

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  TypeNotificationDefaults _defaults = TypeNotificationDefaults();
  bool _loadingDefaults = true;

  @override
  void initState() {
    super.initState();
    _loadDefaults();
  }

  Future<void> _loadDefaults() async {
    final loaded = await NotificationScheduleService.instance.loadTypeDefaults(
      forceRefresh: true,
      preview: true,
    );
    if (!mounted) return;
    setState(() {
      _defaults = loaded;
      _loadingDefaults = false;
    });
  }

  Future<void> _openTypeDefaultEditor(
    String itemType,
    String titleLabel,
  ) async {
    final currentOffsets = List<int>.from(_defaults.offsetsForType(itemType));
    final amountController = TextEditingController(text: '30');
    NotificationUnit selectedUnit = NotificationUnit.minutes;

    final updatedOffsets = await showDialog<List<int>>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            void addMinutes(int mins) {
              if (mins < 0 || currentOffsets.contains(mins)) return;
              setModalState(() {
                currentOffsets.add(mins);
                currentOffsets.sort((a, b) => b.compareTo(a));
              });
            }

            void addCustom() {
              final raw = int.tryParse(amountController.text.trim());
              if (raw == null || raw < 0) return;
              addMinutes(
                NotificationOffset.fromValue(raw, selectedUnit).minutes,
              );
            }

            return AlertDialog(
              title: Text('Avisos para $titleLabel'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Elige con cuánta anticipación quieres recibir un aviso.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: currentOffsets.map((m) {
                        return Chip(
                          label: Text(
                            NotificationOffset(m).formatLabel(),
                            style: const TextStyle(fontSize: 12),
                          ),
                          onDeleted: () {
                            setModalState(() => currentOffsets.remove(m));
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          label: const Text(
                            '+ 1 sem',
                            style: TextStyle(fontSize: 11),
                          ),
                          onPressed: () => addMinutes(10080),
                        ),
                        ActionChip(
                          label: const Text(
                            '+ 2 días',
                            style: TextStyle(fontSize: 11),
                          ),
                          onPressed: () => addMinutes(2880),
                        ),
                        ActionChip(
                          label: const Text(
                            '+ 1 día',
                            style: TextStyle(fontSize: 11),
                          ),
                          onPressed: () => addMinutes(1440),
                        ),
                        ActionChip(
                          label: const Text(
                            '+ 1 hora',
                            style: TextStyle(fontSize: 11),
                          ),
                          onPressed: () => addMinutes(60),
                        ),
                        ActionChip(
                          label: const Text(
                            '+ 30 min',
                            style: TextStyle(fontSize: 11),
                          ),
                          onPressed: () => addMinutes(30),
                        ),
                        ActionChip(
                          label: const Text(
                            '+ Al momento',
                            style: TextStyle(fontSize: 11),
                          ),
                          onPressed: () => addMinutes(0),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        SizedBox(
                          width: 72,
                          child: TextField(
                            controller: amountController,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<NotificationUnit>(
                            value: selectedUnit,
                            isDense: true,
                            decoration: InputDecoration(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            items: NotificationUnit.values
                                .map(
                                  (u) => DropdownMenuItem(
                                    value: u,
                                    child: Text(
                                      u.label,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (u) {
                              if (u != null) {
                                setModalState(() => selectedUnit = u);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          icon: const Icon(Icons.add),
                          onPressed: addCustom,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, currentOffsets),
                  child: const Text('Guardar'),
                ),
              ],
            );
          },
        );
      },
    );

    amountController.dispose();

    if (updatedOffsets != null && mounted) {
      try {
        // Persiste el esquema default por tipo en Supabase para el usuario actual.
        await NotificationScheduleService.instance.saveTypeDefault(
          itemType: itemType,
          offsetMinutes: updatedOffsets,
        );
        setState(() {
          _defaults = _defaults.withOffsetsForType(itemType, updatedOffsets);
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Avisos actualizados para $titleLabel')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'No pudimos guardar tus preferencias de avisos. Vuelve a intentarlo.',
              ),
            ),
          );
        }
      }
    }
  }

  Future<void> _handleLogout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text(
          '¿Estás seguro de que deseas salir? Dejarás de recibir notificaciones en este dispositivo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Salir'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      try {
        await AuthService().signOut();
        if (context.mounted) {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const LoginScreen()),
            (route) => false,
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'No pudimos cerrar tu sesión. Vuelve a intentarlo.',
              ),
            ),
          );
        }
      }
    }
  }

  Widget _buildTypeDefaultTile(String itemType, String label, IconData icon) {
    final offsets = _defaults.offsetsForType(itemType);
    final summary = offsets.isEmpty
        ? 'Sin avisos por defecto'
        : offsets.map((m) => NotificationOffset(m).formatLabel()).join(', ');

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(summary, style: const TextStyle(fontSize: 12)),
      trailing: const Icon(Icons.edit_outlined),
      onTap: () => _openTypeDefaultEditor(itemType, label),
    );
  }

  Widget _settingsCard(List<Widget> children) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final email = Supabase.instance.client.auth.currentUser?.email;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Mi perfil')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                _settingsCard([
                  const Center(
                    child: LightyearOrbit(
                      size: 96,
                      child: CircleAvatar(
                        radius: 26,
                        backgroundColor: lightyearViolet,
                        foregroundColor: Colors.white,
                        child: Icon(Icons.person_outline_rounded, size: 28),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Mi cuenta',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge,
                  ),
                  if (email != null)
                    Text(
                      email,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium,
                    ),
                ]),
                const SizedBox(height: 16),
                Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: theme.colorScheme.primaryContainer,
                      foregroundColor: theme.colorScheme.onPrimaryContainer,
                      child: const Icon(Icons.rocket_launch_rounded),
                    ),
                    title: const Text('Mi consumo'),
                    subtitle: const Text(
                      'Audio, análisis con IA y almacenamiento por mes',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => const UsageScreen(),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _settingsCard([
                  Text('Avisos habituales', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 6),
                  const Text(
                    'Se aplican al crear una actividad. Puedes cambiarlos para cada una.',
                  ),
                  if (_loadingDefaults)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: LinearProgressIndicator(
                        semanticsLabel: 'Cargando avisos',
                      ),
                    )
                  else ...[
                    _buildTypeDefaultTile('task', 'Tareas', Icons.task_alt),
                    _buildTypeDefaultTile(
                      'reminder',
                      'Recordatorios',
                      Icons.alarm,
                    ),
                    _buildTypeDefaultTile('event', 'Eventos', Icons.event),
                  ],
                ]),
                const SizedBox(height: 16),
                _settingsCard([
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: appThemeMode,
                    builder: (context, mode, _) =>
                        DropdownButtonFormField<ThemeMode>(
                          value: mode,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            labelText: 'Apariencia',
                            prefixIcon: Icon(Icons.brightness_6_outlined),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: ThemeMode.system,
                              child: Text('Según el dispositivo'),
                            ),
                            DropdownMenuItem(
                              value: ThemeMode.light,
                              child: Text('Claro'),
                            ),
                            DropdownMenuItem(
                              value: ThemeMode.dark,
                              child: Text('Oscuro'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value != null) setAppTheme(value);
                          },
                        ),
                  ),
                ]),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  icon: const Icon(Icons.logout),
                  label: const Text('Cerrar sesión'),
                  onPressed: () => _handleLogout(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
