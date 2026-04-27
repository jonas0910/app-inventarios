import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../services/api_service.dart';

class InventarioListScreen extends StatefulWidget {
  const InventarioListScreen({super.key});

  @override
  _InventarioListScreenState createState() => _InventarioListScreenState();
}

class _InventarioListScreenState extends State<InventarioListScreen> {
  final _api = ApiService();
  List<dynamic> inventarios = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  void _loadData() async {
    setState(() => loading = true);
    final res = await _api.getInventarios();
    setState(() {
      inventarios = res;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: const Text('Inventarios Asignados'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadData,
          )
        ],
      ),
      body: loading
        ? const Center(child: CircularProgressIndicator())
        : inventarios.isEmpty
            ? const Center(
                child: Text('No hay inventarios en proceso asignados a ti.', style: TextStyle(fontSize: 16, color: Colors.grey)),
              )
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: inventarios.length,
                itemBuilder: (context, i) {
                  final inv = inventarios[i];
                  if (inv['estado'] != 'en_proceso') return const SizedBox.shrink();

                  return Card(
                    elevation: 2,
                    margin: const EdgeInsets.only(bottom: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        context.push('/escanner', extra: inv['id']);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: colorScheme.primary.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(Icons.inventory_2_outlined, color: colorScheme.primary, size: 32),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    inv['nombre'] ?? 'Sin Nombre',
                                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: colorScheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Código: ${inv['codigo']}',
                                    style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 13),
                                  ),
                                  const SizedBox(height: 8),
                                  LinearProgressIndicator(
                                    value: (inv['total_activos_sistema'] ?? 1) > 0 
                                      ? (inv['total_activos_escaneados'] ?? 0) / (inv['total_activos_sistema'] ?? 1) 
                                      : 0,
                                    backgroundColor: Colors.grey.shade300,
                                    color: colorScheme.secondary,
                                    minHeight: 6,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Avance: ${inv['total_activos_escaneados']} / ${inv['total_activos_sistema']} escaneados',
                                    style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(Icons.chevron_right, color: Colors.grey.shade400),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              )
    );
  }
}
