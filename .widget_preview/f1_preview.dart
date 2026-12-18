import 'package:codess_study_hub/core/theme/app_theme.dart';
import 'package:codess_study_hub/shared/widgets/not_found_page.dart';
import 'package:codess_study_hub/shared/widgets/study_states.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

enum _View {
  loading('StudyLoading'),
  empty('StudyEmptyState'),
  error('StudyErrorState'),
  missing('NotFoundPage');

  const _View(this.label);
  final String label;
}

void main() {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) {
          final selected = state.uri.queryParameters['state'];
          final view = _View.values.firstWhere(
            (item) => item.name == selected,
            orElse: () => _View.loading,
          );
          void restart() => context.go('/');
          return Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                switch (view) {
                  // Keep motion enabled only in this visual inspection harness.
                  _View.loading => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: false),
                    child: const StudyLoading(),
                  ),
                  _View.empty => StudyEmptyState(onAction: restart),
                  _View.error => StudyErrorState(onRetry: restart),
                  _View.missing => const NotFoundPage(),
                },
                SafeArea(
                  minimum: const EdgeInsets.all(8),
                  child: Align(
                    alignment: Alignment.topRight,
                    child: PopupMenuButton<_View>(
                      tooltip: 'Select a preview',
                      initialValue: view,
                      onSelected: (next) => context.go('/?state=${next.name}'),
                      itemBuilder: (_) => [
                        for (final item in _View.values)
                          PopupMenuItem(value: item, child: Text(item.label)),
                      ],
                      child: Chip(
                        label: Text(view.label),
                        avatar: const Icon(Icons.expand_more, size: 18),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ],
  );
  runApp(
    MaterialApp.router(
      title: 'F1 state preview',
      debugShowCheckedModeBanner: false,
      theme: appTheme,
      routerConfig: router,
    ),
  );
}
