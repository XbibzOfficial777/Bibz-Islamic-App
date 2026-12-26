// Flutter 3.50 menandai material.dart/cupertino.dart deprecated
// demi package material_ui/cupertino_ui; migrasi itu pekerjaan
// terpisah, app tetap di Material bawaan untuk rilis ini.
// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:background_downloader/background_downloader.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:just_audio/just_audio.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:lottie/lottie.dart';
import 'package:page_turn_animation/page_turn_animation.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:crypto/crypto.dart' as crypto;

part 'core/quran_data.dart';
part 'core/appearance.dart';
part 'core/seasonal_theme.dart';
part 'core/calendar_id.dart';
part 'core/diagnostics.dart';
part 'core/error_reporter.dart';
part 'services/adhan_catalog.dart';
part 'services/update_checker.dart';
part 'services/weather_quake_service.dart';
part 'services/audio_service.dart';
part 'services/prayer_service.dart';
part 'services/download_service.dart';
part 'services/storage_service.dart';
part 'services/tajwid_service.dart';
part 'services/juz_catalog.dart';
part 'services/location_service.dart';
part 'widgets/error_details.dart';
part 'widgets/appearance_card.dart';
part 'widgets/tajwid_panel.dart';
part 'widgets/wavy_progress.dart';
part 'screens/app_shell.dart';
part 'screens/reader_screen.dart';
part 'screens/diagnostics_screen.dart';
part 'screens/downloads_screen.dart';
part 'screens/storage_screen.dart';
part 'screens/search_screen.dart';
part 'screens/prayer_settings_screen.dart';
part 'screens/donate_about_screen.dart';
part 'screens/weather_quake_screen.dart';
part 'screens/tasbih_screen.dart';
