import 'package:material_ui/material_ui.dart';

/// Shown when video gallery permission has not been granted yet.
class PermissionGatePage extends StatelessWidget {
  const PermissionGatePage({
    super.key,
    required this.onRequestPermission,
    required this.onOpenSettings,
    required this.isPermanentlyDenied,
  });

  final VoidCallback onRequestPermission;
  final VoidCallback onOpenSettings;
  final bool isPermanentlyDenied;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.grey.shade900,
                ),
                child: const Icon(
                  Icons.video_collection_rounded,
                  size: 42,
                  color: Color(0xFFFF2C55),
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Let Reel gallery see your videos',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'We need access to the videos on your phone so you can watch, organize, and enjoy them anytime — completely offline.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFF2C55),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                  onPressed: isPermanentlyDenied
                      ? onOpenSettings
                      : onRequestPermission,
                  child: Text(
                    isPermanentlyDenied
                        ? 'Open App Settings'
                        : 'Allow Video Access',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
