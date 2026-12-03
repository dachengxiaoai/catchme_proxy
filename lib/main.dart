import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/adaptive_shell.dart';
import 'app/theme/skin_tokens.dart';
import 'core/state/app_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const ProviderScope(
      child: CatchMeProxyApp(),
    ),
  );
}

class CatchMeProxyApp extends ConsumerWidget {
  const CatchMeProxyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = ref.watch(appControllerProvider.select((s) => s.skin));
    final palette = SkinPalette.of(skin);

    return MaterialApp(
      title: '你追我呀 Proxy',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: palette.isLight ? Brightness.light : Brightness.dark,
        scaffoldBackgroundColor: palette.bgPrimary,
        colorSchemeSeed: palette.accentPrimary,
      ),
      home: const AdaptiveProxyShell(),
    );
  }
}
