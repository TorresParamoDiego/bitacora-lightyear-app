import 'package:flutter/material.dart';
import 'voice_recorder_screen.dart';
import 'activities_screen.dart';
import 'transcriptions_screen.dart';

enum HomeTab { recorder, activities, history }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialTab = HomeTab.recorder});

  final HomeTab initialTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late int _currentIndex = widget.initialTab.index;

  int _activitiesRefreshVersion = 0;
  int _historyRefreshKey = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          const VoiceRecorderScreen(),

          ActivitiesScreen(refreshVersion: _activitiesRefreshVersion),
          TranscriptionsScreen(
            key: ValueKey('history_$_historyRefreshKey'),
            onRecord: () => setState(() => _currentIndex = 0),
          ),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        selectedItemColor: Theme.of(context).colorScheme.primary,
        onTap: (index) {
          if (index == _currentIndex) return;
          setState(() {
            _currentIndex = index;

            if (index == 1) {
              _activitiesRefreshVersion++;
            }
            if (index == 2) _historyRefreshKey++;
          });
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.mic), label: 'Grabar'),
          BottomNavigationBarItem(
            icon: Icon(Icons.list_alt),
            label: 'Actividades',
          ),
          BottomNavigationBarItem(
            // Nuevo ítem de navegación
            icon: Icon(Icons.history),
            label: 'Historial',
          ),
        ],
      ),
    );
  }
}
