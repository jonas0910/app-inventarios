import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiService {
  // Usa 10.0.2.2 para emulador Android, 127.0.0.1 para Windows/Web
  static String baseUrl = 'http://10.10.19.1:8000/api'; 

  static Future<void> loadBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString('api_base_url');
    if (savedUrl != null && savedUrl.isNotEmpty) {
      baseUrl = savedUrl;
    }
  }

  static Future<void> updateBaseUrl(String newUrl) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('api_base_url', newUrl);
    baseUrl = newUrl;
  }

  Future<bool> login(String email, String password) async {
    try {
      print('Intentando login en: $baseUrl/auth/login');
      final response = await http.post(
        Uri.parse('$baseUrl/auth/login'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({'email': email, 'password': password}),
      );
      
      print('Respuesta status: ${response.statusCode}');
      print('Respuesta body: ${response.body}');

      if (response.statusCode == 200) {
        final jsonResponse = jsonDecode(response.body);
        final prefs = await SharedPreferences.getInstance();
        // El backend devuelve data['token']
        final token = jsonResponse['data']['token'];
        await prefs.setString('token', token);
        return true;
      }
      return false;
    } catch (e) {
      print('Error en login: $e');
      return false;
    }
  }

  Future<List<dynamic>> getInventarios() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token') ?? '';

    final response = await http.get(
      Uri.parse('$baseUrl/activos-fijos/inventario'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      }
    );

    if (response.statusCode == 200) {
      final json = jsonDecode(response.body);
      return json['data']['data'] ?? [];
    }
    return [];
  }

  Future<bool> sincronizarMasivo(int invId, List<String> codigos, double? lat, double? lon) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token') ?? '';

    final Map<String, dynamic> body = {
      'codigos': codigos,
      'origen': 'app_mobile',
    };

    if (lat != null && lon != null) {
      body['latitud'] = lat;
      body['longitud'] = lon;
    }

    final response = await http.post(
      Uri.parse('$baseUrl/activos-fijos/inventario/$invId/escanear-masivo'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(body),
    );

    return response.statusCode == 200;
  }

  Future<Map<String, dynamic>?> getInventarioDetalle(int id) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token') ?? '';

    try {
      final response = await http.get(
        Uri.parse('$baseUrl/activos-fijos/inventario/$id'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        }
      );

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        return json['data'];
      }
    } catch (e) {
      print('Error al obtener detalle de inventario: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>?> buscarActivoPorCodigo(String codigo) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token') ?? '';

    try {
      final response = await http.get(
        Uri.parse('$baseUrl/activos-fijos/activos?search=$codigo&per_page=1'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        }
      );

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        final List<dynamic> data = json['data']['data'] ?? [];
        if (data.isNotEmpty) {
          // Buscamos coincidencia exacta en los códigos
          final activo = data.firstWhere((a) => 
            a['codigo_patrimonial'] == codigo || 
            a['codigo_interno'] == codigo || 
            a['codigo_sbn'] == codigo ||
            a['codigo_qr'] == codigo ||
            a['codigo_barras'] == codigo,
            orElse: () => null
          );
          return activo;
        }
      }
    } catch (e) {
      print('Error al buscar activo globalmente: $e');
    }
    return null;
  }
}
