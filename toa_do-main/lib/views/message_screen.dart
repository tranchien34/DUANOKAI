// lib/vehicle_model.dart
import 'package:flutter/material.dart';

class MessScreen extends StatelessWidget {
  const MessScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Thông tin hoạt động'),
        automaticallyImplyLeading: false, // Ẩn nút quay lại
      ),
      body: const Center(
        child: Text(
          'Tin nhắn .',
          style: TextStyle(fontSize: 20),
        ),
      ),
    );
  }
}