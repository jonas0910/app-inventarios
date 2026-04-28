import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api_service.dart';
import 'camera_scanner_screen.dart';

class ScannerScreen extends StatefulWidget {
  final int inventarioId;
  const ScannerScreen({super.key, required this.inventarioId});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> with SingleTickerProviderStateMixin {
  final _api = ApiService();
  
  // Datos del backend
  Map<String, dynamic>? _inventario;
  List<dynamic> _detalles = []; // Todos los detalles
  
  // Listas locales para la UI
  List<dynamic> _pendientes = [];
  List<dynamic> _escaneados = [];

  final TextEditingController _manualController = TextEditingController();
  bool _loading = true;
  bool _enviando = false;
  
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _fetchDetalles();
  }

  Future<void> _fetchDetalles() async {
    setState(() => _loading = true);
    final data = await _api.getInventarioDetalle(widget.inventarioId);
    
    if (data != null) {
      _inventario = data;
      _detalles = data['detalles'] ?? [];
      
      _clasificarBienes();
      // Una vez clasificados los del servidor, cargamos los locales
      await _loadSavedScans();
    }
    
    setState(() => _loading = false);
  }

  Future<void> _saveScansLocally() async {
    final prefs = await SharedPreferences.getInstance();
    // Guardamos solo los que tienen código temporal (no sincronizados)
    final scans = _escaneados
        .where((d) => d['codigo_escaneado_temporal'] != null)
        .map((d) => jsonEncode(d))
        .toList();
    
    await prefs.setStringList('scanned_items_${widget.inventarioId}', scans);
  }

  Future<void> _loadSavedScans() async {
    final prefs = await SharedPreferences.getInstance();
    final savedScans = prefs.getStringList('scanned_items_${widget.inventarioId}');
    
    if (savedScans != null && savedScans.isNotEmpty) {
      for (var scanJson in savedScans) {
        try {
          final scan = jsonDecode(scanJson);
          final codigo = scan['codigo_escaneado_temporal'];
          
          // Evitar duplicados si el servidor ya lo tiene (aunque no debería estar en la lista local si ya se sincronizó)
          bool yaExiste = _escaneados.any((d) => 
            d['codigo_escaneado_temporal'] == codigo || 
            (d['activo'] != null && d['activo']['codigo_patrimonial'] == codigo)
          );

          if (!yaExiste) {
            // Si el código estaba en pendientes, lo movemos
            final pendingIdx = _pendientes.indexWhere((d) {
              final activo = d['activo'];
              return activo != null && (
                activo['codigo_patrimonial'] == codigo || 
                activo['codigo_interno'] == codigo || 
                activo['codigo_qr'] == codigo
              );
            });

            if (pendingIdx != -1) {
              final item = _pendientes.removeAt(pendingIdx);
              item['encontrado'] = true;
              item['codigo_escaneado_temporal'] = codigo;
              _escaneados.insert(0, item);
            } else {
              // Si no estaba en pendientes (era global o sobrante), lo agregamos directo
              _escaneados.insert(0, scan);
            }
          }
        } catch (e) {
          print('Error al cargar scan local: $e');
        }
      }
      setState(() {});
    }
  }

  void _clasificarBienes() {
    _pendientes.clear();
    _escaneados.clear();
    
    for (var detalle in _detalles) {
      // Backend puede devolver 'encontrado' como bool o int
      bool encontrado = detalle['encontrado'] == 1 || detalle['encontrado'] == true;
      if (encontrado) {
        _escaneados.add(detalle);
      } else {
        _pendientes.add(detalle);
      }
    }
  }

  Future<void> _escanearCodigo(String codigo) async {
    if (codigo.isEmpty) return;

    // 1. Buscar en pendientes (local)
    final index = _pendientes.indexWhere((d) {
      final activo = d['activo'];
      if (activo != null) {
        return activo['codigo_patrimonial'] == codigo || 
               activo['codigo_interno'] == codigo || 
               activo['codigo_sbn'] == codigo ||
               activo['codigo_qr'] == codigo ||
               activo['codigo_barras'] == codigo;
      }
      return d['codigo_escaneado'] == codigo;
    });

    if (index != -1) {
      setState(() {
        final item = _pendientes.removeAt(index);
        item['encontrado'] = true;
        item['codigo_escaneado_temporal'] = codigo;
        _escaneados.insert(0, item);
        _manualController.clear();
      });
      await _saveScansLocally();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Activo $codigo encontrado!'), backgroundColor: Colors.green)
      );
      return;
    }

    // 2. Verificar si ya fue escaneado
    final yaEscaneado = _escaneados.any((d) {
      final activo = d['activo'];
      if (activo != null) {
        return activo['codigo_patrimonial'] == codigo || 
               activo['codigo_interno'] == codigo || 
               activo['codigo_sbn'] == codigo ||
               activo['codigo_qr'] == codigo ||
               activo['codigo_barras'] == codigo;
      }
      return d['codigo_escaneado'] == codigo || d['codigo_escaneado_temporal'] == codigo;
    });

    if (yaEscaneado) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Este activo ya fue escaneado.'), backgroundColor: Colors.orange)
      );
      return;
    }

    // 3. Buscar globalmente en el sistema
    setState(() => _loading = true);
    final activoGlobal = await _api.buscarActivoPorCodigo(codigo);
    setState(() => _loading = false);

    if (activoGlobal != null) {
      // Encontrado en el sistema pero no en este inventario
      bool? confirmar = await _mostrarDialogoConfirmacion(
        'Activo Encontrado',
        'El activo "${activoGlobal['descripcion']}" existe en el sistema pero no está asignado a este inventario. ¿Desea agregarlo?',
      );

      if (confirmar == true) {
        setState(() {
          _escaneados.insert(0, {
            'inventario_id': widget.inventarioId,
            'activo_id': activoGlobal['id'],
            'activo': activoGlobal,
            'encontrado': true,
            'codigo_escaneado_temporal': codigo,
          });
          _manualController.clear();
        });
        await _saveScansLocally();
      }
    } else {
      // No existe en el sistema
      bool? confirmar = await _mostrarDialogoConfirmacion(
        'Activo No Registrado',
        'El código "$codigo" no existe en el sistema. ¿Desea agregarlo como un activo sobrante?',
      );

      if (confirmar == true) {
        setState(() {
          _escaneados.insert(0, {
            'inventario_id': widget.inventarioId,
            'activo_id': null,
            'activo': {'descripcion': 'Activo no registrado (Sobrante)', 'codigo_patrimonial': codigo},
            'encontrado': false,
            'codigo_escaneado_temporal': codigo,
          });
          _manualController.clear();
        });
        await _saveScansLocally();
      }
    }
  }

  Future<bool?> _mostrarDialogoConfirmacion(String titulo, String mensaje) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(titulo),
        content: Text(mensaje),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('CANCELAR')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('AGREGAR')),
        ],
      ),
    );
  }

  Future<void> _sincronizar() async {
    // Buscar los que marcamos temporalmente pero aún no enviamos
    final codigosAEnviar = _escaneados
        .where((d) => d['codigo_escaneado_temporal'] != null)
        .map<String>((d) => d['codigo_escaneado_temporal'].toString())
        .toList();

    if (codigosAEnviar.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay activos nuevos para sincronizar.'))
      );
      return;
    }

    setState(() => _enviando = true);

    bool ok = await _api.sincronizarMasivo(
      widget.inventarioId,
      codigosAEnviar,
      null, // lat
      null, // lon
    );

    setState(() => _enviando = false);

    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('¡${codigosAEnviar.length} activos sincronizados!'),
          backgroundColor: Colors.green,
        ),
      );
      // Limpiar localmente tras éxito
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('scanned_items_${widget.inventarioId}');
      
      // Recargar desde backend para limpiar estados temporales
      await _fetchDetalles();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Error al sincronizar con el servidor.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: Text(_inventario != null ? _inventario!['codigo'] : 'Escaneo'),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: colorScheme.secondary,
          indicatorWeight: 4,
          tabs: [
            Tab(text: 'Pendientes (${_pendientes.length})'),
            Tab(text: 'Escaneados (${_escaneados.length})'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Panel de escaneo
                Container(
                  padding: const EdgeInsets.all(16),
                  color: Colors.white,
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _manualController,
                          decoration: InputDecoration(
                            hintText: 'Ingresar código...',
                            prefixIcon: const Icon(Icons.keyboard),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                          ),
                          onSubmitted: (val) => _escanearCodigo(val.trim()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () => _escanearCodigo(_manualController.text.trim()),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colorScheme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.all(16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        child: const Icon(Icons.send),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () async {
                          final result = await Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const CameraScannerScreen()),
                          );
                          if (result != null && result is String) {
                            _escanearCodigo(result);
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colorScheme.secondary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.all(16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        child: const Icon(Icons.camera_alt),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, thickness: 1),

                // Listas
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildList(_pendientes, false),
                      _buildList(_escaneados, true),
                    ],
                  ),
                ),

                // Botón Sincronizar
                SafeArea(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 4, offset: const Offset(0, -2))
                      ],
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colorScheme.secondary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: _enviando
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : const Icon(Icons.cloud_sync),
                        label: Text(_enviando ? 'Sincronizando...' : 'Sincronizar Escaneados Recientes'),
                        onPressed: _enviando ? null : _sincronizar,
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildList(List<dynamic> lista, bool isScanned) {
    if (lista.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(isScanned ? Icons.check_circle_outline : Icons.inventory_2_outlined, size: 64, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            Text(isScanned ? 'Aún no hay bienes escaneados' : 'No hay bienes pendientes', style: TextStyle(color: Colors.grey.shade600, fontSize: 16)),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: lista.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final item = lista[i];
        final activo = item['activo'] != null ? Map<String, dynamic>.from(item['activo']) : null;
        final isTemp = item['codigo_escaneado_temporal'] != null;

        return Card(
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: isTemp ? const BorderSide(color: Colors.orange, width: 1) : BorderSide.none,
          ),
          child: InkWell(
            onTap: () => _mostrarDetalles(activo),
            borderRadius: BorderRadius.circular(8),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: isScanned ? Colors.green.withOpacity(0.1) : Colors.orange.withOpacity(0.1),
                child: Icon(
                  isScanned ? Icons.check : Icons.hourglass_empty,
                  color: isScanned ? Colors.green : Colors.orange,
                ),
              ),
              title: Text(activo?['descripcion'] ?? 'Activo no disponible', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  Text('Cod: ${activo?['codigo_patrimonial'] ?? activo?['codigo_interno'] ?? item['codigo_escaneado'] ?? 'S/C'}'),
                  if (isTemp)
                    const Padding(
                      padding: EdgeInsets.only(top: 4.0),
                      child: Text('Pendiente de sincronizar', style: TextStyle(color: Colors.orange, fontSize: 12, fontWeight: FontWeight.bold)),
                    )
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _mostrarDetalles(Map<String, dynamic>? activo) {
    if (activo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('La información detallada no está disponible para este activo.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            top: 24.0, left: 24.0, right: 24.0,
            bottom: MediaQuery.of(context).padding.bottom + 24.0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 50,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                activo['descripcion'] ?? 'Sin descripción',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              const Divider(),
              _buildDetailRow('Cód. Patrimonial', activo['codigo_patrimonial'] ?? 'N/A'),
              _buildDetailRow('Cód. Interno', activo['codigo_interno'] ?? 'N/A'),
              _buildDetailRow('Marca', activo['marca'] ?? 'N/A'),
              _buildDetailRow('Modelo', activo['modelo'] ?? 'N/A'),
              _buildDetailRow('Serie', activo['serie'] ?? 'N/A'),
              _buildDetailRow('Estado Físico', activo['estado'] ?? 'N/A'),
              if (activo['ubicacion'] != null)
                _buildDetailRow('Ubicación', activo['ubicacion']['nombre'] ?? 'N/A'),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cerrar'),
                ),
              )
            ],
          ),
        );
      },
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.grey),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _manualController.dispose();
    _tabController.dispose();
    super.dispose();
  }
}
