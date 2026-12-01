import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

const int kPort = 4040;

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Text Sender / Receiver',
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

/// Start screen: choose whether this device sends or receives text.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Text Sender / Receiver')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.send),
              label: const Text('I am the SENDER'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SenderPage()),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.download),
              label: const Text('I am the RECEIVER'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ReceiverPage()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// RECEIVER: opens a TCP server and displays each newline-terminated message.
class ReceiverPage extends StatefulWidget {
  const ReceiverPage({super.key});

  @override
  State<ReceiverPage> createState() => _ReceiverPageState();
}

class _ReceiverPageState extends State<ReceiverPage> {
  ServerSocket? _server;
  StreamSubscription<Socket>? _serverSubscription;
  final Set<Socket> _clients = <Socket>{};
  final List<String> _messages = <String>[];

  String _ips = 'Looking up IP address...';
  String _status = 'Starting server...';

  @override
  void initState() {
    super.initState();
    _startServer();
    _loadIps();
  }

  Future<void> _loadIps() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final addresses = interfaces
          .expand((interface) => interface.addresses)
          .map((address) => address.address)
          .toSet()
          .join('   ');

      if (!mounted) return;
      setState(() {
        _ips = addresses.isEmpty ? 'No network found' : addresses;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _ips = 'IP lookup failed: $error');
    }
  }

  Future<void> _startServer() async {
    try {
      final server = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        kPort,
      );

      // The page may have been closed while the server was starting.
      if (!mounted) {
        await server.close();
        return;
      }

      _server = server;
      setState(() => _status = 'Listening on port $kPort');

      _serverSubscription = server.listen(
        _handleClient,
        onError: (Object error) {
          if (mounted) {
            setState(() => _status = 'Server error: $error');
          }
        },
        onDone: () {
          if (mounted) {
            setState(() => _status = 'Server stopped');
          }
        },
        cancelOnError: false,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = 'Could not start server: $error');
    }
  }

  void _handleClient(Socket client) {
    _clients.add(client);

    utf8.decoder
        .bind(client)
        .transform(const LineSplitter())
        .listen(
      (message) {
        if (!mounted) return;
        setState(() => _messages.insert(0, message));
      },
      onError: (Object error) {
        _clients.remove(client);
        client.destroy();
      },
      onDone: () {
        _clients.remove(client);
        client.destroy();
      },
      cancelOnError: true,
    );
  }

  @override
  void dispose() {
    _serverSubscription?.cancel();
    _server?.close();

    for (final client in _clients) {
      client.destroy();
    }
    _clients.clear();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Receiver')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your IP address(es): $_ips',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(_status),
            const Divider(height: 32),
            Text(
              'Received text:',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Expanded(
              child: _messages.isEmpty
                  ? const Center(child: Text('Waiting for text...'))
                  : ListView.builder(
                      itemCount: _messages.length,
                      itemBuilder: (context, index) => Card(
                        child: ListTile(
                          title: Text(
                            _messages[index],
                            style: const TextStyle(fontSize: 20),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// SENDER: connects to the receiver's IP address and sends text.
class SenderPage extends StatefulWidget {
  const SenderPage({super.key});

  @override
  State<SenderPage> createState() => _SenderPageState();
}

class _SenderPageState extends State<SenderPage> {
  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _textController = TextEditingController();

  Socket? _socket;
  StreamSubscription<dynamic>? _socketSubscription;
  bool _isConnected = false;
  bool _isConnecting = false;
  String _status = 'Not connected';

  Future<void> _connect() async {
    final ip = _ipController.text.trim();

    if (ip.isEmpty) {
      setState(() => _status = 'Enter the receiver IP address');
      return;
    }

    setState(() {
      _isConnecting = true;
      _isConnected = false;
      _status = 'Connecting...';
    });

    await _socketSubscription?.cancel();
    _socket?.destroy();
    _socket = null;

    try {
      final socket = await Socket.connect(
        ip,
        kPort,
        timeout: const Duration(seconds: 5),
      );

      if (!mounted) {
        socket.destroy();
        return;
      }

      _socket = socket;
      _isConnected = true;

      _socketSubscription = socket.listen(
        (_) {
          // This app does not expect incoming application messages.
        },
        onError: (Object error) {
          if (!mounted || !identical(_socket, socket)) return;
          setState(() {
            _isConnected = false;
            _status = 'Connection error: $error';
          });
          socket.destroy();
        },
        onDone: () {
          if (!mounted || !identical(_socket, socket)) return;
          setState(() {
            _isConnected = false;
            _status = 'Receiver disconnected';
          });
          _socket = null;
        },
        cancelOnError: true,
      );

      setState(() {
        _isConnecting = false;
        _status = 'Connected to $ip:$kPort';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isConnecting = false;
        _isConnected = false;
        _socket = null;
        _status = 'Connection failed: $error';
      });
    }
  }

  Future<void> _send() async {
    final message = _textController.text.trim();

    if (message.isEmpty) return;

    final socket = _socket;
    if (socket == null || !_isConnected) {
      setState(() => _status = 'Connect to the receiver first');
      return;
    }

    try {
      socket.write('${message.replaceAll('\n', ' ')}\n');
      await socket.flush();

      if (!mounted) return;
      _textController.clear();
      setState(() => _status = 'Sent: $message');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isConnected = false;
        _socket = null;
        _status = 'Send failed: $error';
      });
      socket.destroy();
    }
  }

  @override
  void dispose() {
    _socketSubscription?.cancel();
    _socket?.destroy();
    _ipController.dispose();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sender')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _ipController,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: "Receiver's IP address (e.g. 192.168.1.10)",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _isConnecting ? null : _connect,
                child: Text(_isConnecting ? 'Connecting...' : 'Connect'),
              ),
            ),
            const SizedBox(height: 8),
            Text(_status),
            const Divider(height: 32),
            TextField(
              controller: _textController,
              decoration: const InputDecoration(
                labelText: 'Type text to send',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _send(),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                icon: const Icon(Icons.send),
                label: const Text('Send'),
                onPressed: _isConnected ? _send : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
