import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:stow_client/stow_client.dart';

import '../controllers/stow_items_controller.dart';
import '../models/device.dart';
import '../services/device_manager.dart';
import '../widgets/stow_item_tile.dart';
import 'shell.dart';

class DeviceScreen extends StatelessWidget {
  final ConnectedDevice device;

  const DeviceScreen({super.key, required this.device});

  @override
  Widget build(BuildContext context) {
    context.watch<DeviceManager>();
    final hasAppBar = Scaffold.maybeOf(context)?.hasAppBar ?? false;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= kWideLayoutBreakpoint;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!hasAppBar) _DeviceHeader(device: device),
            Expanded(
              child: _StowBody(device: device, isWide: isWide),
            ),
          ],
        );
      },
    );
  }
}

class _StowBody extends StatelessWidget {
  final ConnectedDevice device;
  final bool isWide;
  const _StowBody({required this.device, required this.isWide});

  @override
  Widget build(BuildContext context) {
    final client = device.stowClient;
    if (device.status == ConnectionStatus.connecting) {
      return const Center(child: CircularProgressIndicator());
    }
    if (device.status == ConnectionStatus.error) {
      return const Center(child: Text('Connection failed'));
    }
    if (device.status != ConnectionStatus.connected || client == null) {
      return const Center(child: Text('Disconnected'));
    }
    return _StowDeviceBody(device: device, client: client, isWide: isWide);
  }
}

class _StowDeviceBody extends StatefulWidget {
  final ConnectedDevice device;
  final StowClient client;
  final bool isWide;
  const _StowDeviceBody({
    required this.device,
    required this.client,
    required this.isWide,
  });

  @override
  State<_StowDeviceBody> createState() => _StowDeviceBodyState();
}

class _StowDeviceBodyState extends State<_StowDeviceBody> {
  late StowItemsController _controller;
  int? _deviceNameItemId;

  @override
  void initState() {
    super.initState();
    _controller = _attachController(widget.client);
  }

  @override
  void didUpdateWidget(covariant _StowDeviceBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.client != widget.client) {
      _controller.removeListener(_syncDeviceName);
      _controller.dispose();
      _controller = _attachController(widget.client);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncDeviceName);
    _controller.dispose();
    super.dispose();
  }

  StowItemsController _attachController(StowClient client) {
    final controller = StowItemsController(client);
    _deviceNameItemId = controller.items
        .where((it) => it.name == 'DeviceName')
        .map((it) => it.id)
        .firstOrNull;
    controller.addListener(_syncDeviceName);
    return controller;
  }

  void _syncDeviceName() {
    final id = _deviceNameItemId;
    if (id == null) return;
    final value = _controller.stateFor(id).lastValue;
    final name = (value is String && value.isNotEmpty) ? value : null;
    if (!mounted) return;
    context.read<DeviceManager>().setDeviceDisplayName(widget.device.id, name);
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _controller,
      child: Column(
        children: [
          _StowToolbar(controller: _controller),
          const _CategoryChips(),
          Expanded(
            child: _StowItemsList(
              controller: _controller,
              isWide: widget.isWide,
            ),
          ),
        ],
      ),
    );
  }
}

class _StowToolbar extends StatelessWidget {
  final StowItemsController controller;
  const _StowToolbar({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search),
                hintText: 'Search items',
                border: OutlineInputBorder(),
              ),
              onChanged: controller.setSearch,
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Get all',
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              final err = await controller.getAll();
              if (err != null && context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(err)));
              }
            },
          ),
          PopupMenuButton<StowSortMode>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort),
            onSelected: controller.setSort,
            itemBuilder: (_) => const [
              PopupMenuItem(value: StowSortMode.byId, child: Text('By ID')),
              PopupMenuItem(
                value: StowSortMode.nameAsc,
                child: Text('Name A→Z'),
              ),
              PopupMenuItem(
                value: StowSortMode.nameDesc,
                child: Text('Name Z→A'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CategoryChips extends StatelessWidget {
  const _CategoryChips();

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<StowItemsController>();
    final categories = controller.allCategories();
    if (categories.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: SizedBox(
        height: 36,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: categories.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, index) {
            final cat = categories[index];
            final selected = controller.selectedCategories.contains(cat);
            return FilterChip(
              label: Text(cat),
              selected: selected,
              onSelected: (_) => controller.toggleCategory(cat),
            );
          },
        ),
      ),
    );
  }
}

class _StowItemsList extends StatelessWidget {
  final StowItemsController controller;
  final bool isWide;
  const _StowItemsList({required this.controller, required this.isWide});

  @override
  Widget build(BuildContext context) {
    final filtered = context.watch<StowItemsController>().filteredItems();
    if (filtered.isEmpty) {
      return const Center(child: Text('No items match the current filter'));
    }
    final list = ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: filtered.length,
      itemBuilder: (context, index) => StowItemTile(
        key: ValueKey(filtered[index].id),
        item: filtered[index],
        controller: controller,
      ),
    );
    if (!isWide) return list;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: list,
      ),
    );
  }
}

class _DeviceHeader extends StatelessWidget {
  final ConnectedDevice device;

  const _DeviceHeader({required this.device});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.displayName,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(
                  device.subtitle,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          _ConnectToggleButton(device: device),
        ],
      ),
    );
  }
}

class _ConnectToggleButton extends StatelessWidget {
  final ConnectedDevice device;

  const _ConnectToggleButton({required this.device});

  @override
  Widget build(BuildContext context) {
    final isConnected = device.status == ConnectionStatus.connected;
    final isConnecting = device.status == ConnectionStatus.connecting;

    return ElevatedButton(
      onPressed: isConnecting
          ? null
          : () => context.read<DeviceManager>().toggleConnection(device.id),
      style: ElevatedButton.styleFrom(
        backgroundColor: isConnected
            ? Colors.red.shade700
            : Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
      ),
      child: isConnecting
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Text(isConnected ? 'Disconnect' : 'Connect'),
    );
  }
}
