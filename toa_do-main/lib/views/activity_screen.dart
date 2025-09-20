// lib/vehicle_model.dart
import 'package:flutter/material.dart';

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Thông tin hoạt động'),
        automaticallyImplyLeading: false, // Ẩn nút quay lại
      ),
      body: const Center(
        child: Text(
          'Thông tin xe.',
          style: TextStyle(fontSize: 20),
        ),
      ),
    );
  }
}