import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

const ownerDashboardUri = 'https://barberly-1f089.web.app/';
const _allowedHost = 'barberly-1f089.web.app';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BarberlyOwnerApp());
}

class BarberlyOwnerApp extends StatelessWidget {
  const BarberlyOwnerApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'BARBERLY — المالك',
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF173D35),
            primary: const Color(0xFF173D35),
            secondary: const Color(0xFFC6F36B),
          ),
          scaffoldBackgroundColor: const Color(0xFFF3F6F3),
        ),
        home: const OwnerDashboardPage(),
      );
}

class OwnerDashboardPage extends StatefulWidget {
  const OwnerDashboardPage({super.key});

  @override
  State<OwnerDashboardPage> createState() => _OwnerDashboardPageState();
}

class _OwnerDashboardPageState extends State<OwnerDashboardPage> {
  late final WebViewController _controller;
  int _progress = 0;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFF3F6F3))
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (value) {
          if (mounted) setState(() => _progress = value);
        },
        onPageStarted: (_) {
          if (mounted) setState(() {
            _failed = false;
            _progress = 0;
          });
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true && mounted) {
            setState(() => _failed = true);
          }
        },
        onNavigationRequest: (request) async {
          final uri = Uri.tryParse(request.url);
          if (uri == null) return NavigationDecision.prevent;
          if (uri.scheme == 'https' && uri.host == _allowedHost) {
            return NavigationDecision.navigate;
          }
          if (uri.scheme == 'https' || uri.scheme == 'mailto' || uri.scheme == 'tel') {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
          return NavigationDecision.prevent;
        },
      ))
      ..loadRequest(Uri.parse(ownerDashboardUri));
  }

  Future<bool> _handleBack() async {
    if (await _controller.canGoBack()) {
      await _controller.goBack();
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (!didPop && !await _handleBack() && mounted) return;
          if (!didPop && mounted && !await _controller.canGoBack()) {
            // Keep the owner session open at the dashboard root.
          }
        },
        child: Scaffold(
          appBar: AppBar(
            title: const Text('BARBERLY · مركز المالك',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
            actions: [
              IconButton(
                tooltip: 'تحديث اللوحة',
                onPressed: () {
                  setState(() {
                    _failed = false;
                    _progress = 0;
                  });
                  _controller.reload();
                },
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
            bottom: _progress < 100
                ? PreferredSize(
                    preferredSize: const Size.fromHeight(3),
                    child: LinearProgressIndicator(
                      value: _progress == 0 ? null : _progress / 100,
                      minHeight: 3,
                    ),
                  )
                : null,
          ),
          body: _failed
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_rounded, size: 48),
                        const SizedBox(height: 14),
                        const Text('تعذر الاتصال بلوحة الإدارة',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        const Text('تحقق من الإنترنت ثم أعد المحاولة.',
                            textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () {
                            setState(() => _failed = false);
                            _controller.reload();
                          },
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                )
              : WebViewWidget(controller: _controller),
        ),
      );
}
