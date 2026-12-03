import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:my_shop/app.dart';
import 'package:my_shop/core/data/services/storage_service.dart';
import 'package:my_shop/core/network/api_helper.dart';
import 'package:my_shop/features/auth/data/models/auth_models.dart';
import 'package:my_shop/core/network/api_client.dart';
import 'package:my_shop/core/notifications/notification_service.dart';
import 'package:my_shop/features/orders/presentation/widgets/lalamove_delivery_top_banner.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthService {
  static const String _authPath = '/api/shop/auth';

  static final AuthService instance = AuthService._();
  AuthService._();

  Future<String?> getAccessToken() async {
    return await StorageService.instance.getToken();
  }

  Future<bool> get isLoggedIn async {
    final token = await getAccessToken();
    return token != null && token.isNotEmpty;
  }

  Future<AuthResponse> login({
    required String usernameOrEmail,
    required String password,
  }) async {
    try {
      final response = await ApiClient().dio.post(
        '$_authPath/login',
        data: {'emailOrUsername': usernameOrEmail, 'password': password},
      );

      final body = response.data;
      final authResponse = AuthResponse.fromJson(body);

      if (authResponse.success && authResponse.token != null) {
        await StorageService.instance.saveTokens(
          token: authResponse.token!,
          refreshToken: authResponse.refreshToken ?? authResponse.token!,
        );

        // Mirror token to SharedPreferences so the background service isolate can read it
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('auth_token', authResponse.token!);
        // Mirror the base URL too (emulator uses 10.0.2.2, devices use the real domain)
        await prefs.setString('base_url', ApiClient().dio.options.baseUrl);

        // Remove from the logged-out topic so they don't get the reminder
        try {
          await FirebaseMessaging.instance.unsubscribeFromTopic('shop_logged_out');
        } catch (_) {}

        if (authResponse.userInfo != null) {
          await StorageService.instance.saveUserInfo(authResponse.userInfo!);
        }
        FlutterBackgroundService().startService();
      }

      return authResponse;
    } on DioException catch (e) {
      final error = ApiHelper.handleError(e, context: 'AuthService.login');
      if (e.response?.data != null) {
        try {
          return AuthResponse.fromJson(e.response!.data);
        } catch (_) {}
      }
      return AuthResponse(success: false, message: error.message);
    } catch (e) {
      final error = ApiHelper.handleError(e, context: 'AuthService.login');
      return AuthResponse(success: false, message: error.message);
    }
  }

  Future<bool> confirmPassword({
    required String usernameOrEmail,
    required String password,
  }) async {
    try {
      final response = await ApiClient().dio.post(
        '$_authPath/confirm-password',
        data: {'emailOrUsername': usernameOrEmail, 'password': password},
      );

      if (response.data is bool) {
        return response.data;
      }
      if (response.data is Map && response.data.containsKey('data')) {
        return response.data['data'] == true;
      }
      return response.data?.toString() == 'true';
    } catch (e) {
      debugPrint('[AuthService.confirmPassword] Error: $e');
      return false;
    }
  }

  Future<AuthResponse> registerShop({
    required String shopName,
    required String ownerName,
    required String phone,
    String? email,
  }) async {
    try {
      final response = await ApiClient().dio.post(
        '/api/shop-register',
        data: {
          'shopName': shopName,
          'ownerName': ownerName,
          'phone': phone,
          if (email != null && email.isNotEmpty) 'email': email,
        },
      );

      return AuthResponse(
        success: response.data['success'] == true,
        message: response.data['message'] ?? 'Application submitted',
      );
    } on DioException catch (e) {
      final error = ApiHelper.handleError(e, context: 'AuthService.registerShop');
      return AuthResponse(success: false, message: error.message);
    } catch (e) {
      final error = ApiHelper.handleError(e, context: 'AuthService.registerShop');
      return AuthResponse(success: false, message: error.message);
    }
  }


  Future<void> logout() async {
    try {
      await NotificationService().unregisterDevice();
      FlutterBackgroundService().invoke('stopService');

      // Clear the token mirror from SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('auth_token');
      await prefs.remove('bg_shop_id');
      
      // Subscribe to the logged-out topic to receive the daily reminder
      try {
        await FirebaseMessaging.instance.subscribeToTopic('shop_logged_out');
      } catch (_) {}

      final refreshToken = await StorageService.instance.getRefreshToken();
      if (refreshToken != null && refreshToken.isNotEmpty) {
        await ApiClient().dio.post(
          '$_authPath/logout',
          data: {'refreshToken': refreshToken},
        );
      }
    } catch (e) {
      debugPrint('[AuthService.logout] API error (ignored): $e');
    } finally {
      LalamoveDeliveryBannerController.instance.reset();
      await StorageService.instance.clearAll();
    }
  }

  Future<bool> deleteAccount() async {
    try {
      await ApiClient().dio.delete('$_authPath/delete-account');
      LalamoveDeliveryBannerController.instance.reset();
      await NotificationService().unregisterDevice();
      await StorageService.instance.clearAll();
      return true;
    } on DioException catch (e) {
      debugPrint('[AuthService.deleteAccount] API error: ${ApiHelper.handleError(e).message}');
      return false;
    } catch (e) {
      debugPrint('[AuthService.deleteAccount] Error: $e');
      return false;
    }
  }

  Future<void> logoutWithRedirect() async {
    await logout();
    App.navigatorKey.currentState?.pushNamedAndRemoveUntil(
      '/login',
      (route) => false,
    );
  }

  Future<String?> performRefresh(Dio dio) async {
    final refreshToken = await StorageService.instance.getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      debugPrint('[AuthService.performRefresh] No refresh token stored - logging out');
      return null;
    }

    try {
      final response = await dio.post(
        '$_authPath/refresh',
        data: {'refreshToken': refreshToken},
        options: Options(headers: {'Authorization': ''}),
      );

      if (response.statusCode != null &&
          response.statusCode! >= 200 &&
          response.statusCode! < 300 &&
          response.data != null) {
        final data = response.data['data'];
        if (data == null) return null;

        final newToken =
            data['token'] as String? ?? data['accessToken'] as String? ?? '';
        final newRefreshToken = data['refreshToken'] as String?;

        if (newToken.isNotEmpty) {
          await StorageService.instance.saveTokens(
            token: newToken,
            refreshToken: newRefreshToken ?? refreshToken,
          );
          // Keep SharedPreferences mirror in sync for background service
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('auth_token', newToken);
          debugPrint('[AuthService.performRefresh] Token refreshed successfully');
          return newToken;
        }
      }
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      debugPrint('[AuthService.performRefresh] API error (status=$statusCode): ${ApiHelper.handleError(e).message}');

      // Refresh token ကုန်သွားတာ သို့မဟုတ် invalid ဖြစ်နေတာ - storage ကို clear လုပ်ပါ
      if (statusCode == 401 || statusCode == 403 || statusCode == 422) {
        debugPrint('[AuthService.performRefresh] Refresh token expired/invalid - clearing storage');
        LalamoveDeliveryBannerController.instance.reset();
        await StorageService.instance.clearAll();
        return null;
      }
      
      // For network errors or 500 errors, throw so we don't log the user out
      rethrow;
    } catch (e) {
      debugPrint('[AuthService.performRefresh] Unexpected error: $e');
      rethrow;
    }
    return null;
  }
}
