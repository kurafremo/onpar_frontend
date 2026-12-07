import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import 'state_feedback_widget.dart';

class ErpErrorBoundary extends StatefulWidget {
  final Widget child;

  const ErpErrorBoundary({
    super.key,
    required this.child,
  });

  static void initializeGlobalErrorHandling() {
    ErrorWidget.builder = (FlutterErrorDetails details) {
      return Material(
        color: AppColors.backgroundLight,
        child: StateFeedbackWidget.notFound(
          title: 'Sayfa Bulunamadı veya Henüz Yapım Aşamasında',
          message:
              'İstenen ekran veya servis şu anda yanıt vermiyor ya da bakım aşamasında olabilir.',
        ),
      );
    };
  }

  static Route<dynamic> onUnknownRoute(RouteSettings settings) {
    return MaterialPageRoute(
      settings: settings,
      builder: (context) => Scaffold(
        backgroundColor: AppColors.bg(context),
        appBar: AppBar(
          title: const Text('On-Par & Toros ERP'),
        ),
        body: StateFeedbackWidget.notFound(
          title: 'Sayfa Bulunamadı veya Henüz Yapım Aşamasında',
          message:
              'Aradığınız rota (${settings.name ?? "Bilinmeyen Sayfa"}) sistemde mevcut değil veya henüz yapım aşamasındadır.',
          onRetry: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
        ),
      ),
    );
  }

  @override
  State<ErpErrorBoundary> createState() => _ErpErrorBoundaryState();
}

class _ErpErrorBoundaryState extends State<ErpErrorBoundary> {
  Object? _caughtError;

  @override
  void initState() {
    super.initState();
    ErpErrorBoundary.initializeGlobalErrorHandling();
  }

  void _resetError() {
    setState(() {
      _caughtError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_caughtError != null) {
      return Scaffold(
        backgroundColor: AppColors.bg(context),
        body: StateFeedbackWidget.error(
          error: _caughtError,
          onRetry: _resetError,
        ),
      );
    }
    return widget.child;
  }
}
