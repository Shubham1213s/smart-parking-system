import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  runApp(const ParkingApp());
}

class ParkingApp extends StatelessWidget {
  const ParkingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Parking System',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: const ParkingHome(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class ParkingHome extends StatefulWidget {
  const ParkingHome({super.key});

  @override
  State<ParkingHome> createState() => _ParkingHomeState();
}

Future<void> initiateUPIPayment(double amount) async {
  // Your UPI details
  final upiID = "saptasagare2010@oksbi";
  final name = "Smart Parking System Demo";
  final txnNote = "Parking Charges Demo";

  final uri = Uri(
    scheme: 'upi',
    host: 'pay',
    queryParameters: {
      'pa': upiID,                // UPI ID
      'pn': name,                 // Payee Name
      'tn': txnNote,              // Transaction Note
      'am': amount.toString(),    // Amount
      'cu': 'INR'                 // Currency
    },
  );

  try {
    // Force user to choose between GPay, PhonePe, Paytm etc.
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw Exception("UPI apps not found");
    }
  } catch (e) {
    debugPrint("Error: $e");
  }
}


class _ParkingHomeState extends State<ParkingHome> {
  final client = MqttServerClient('broker.hivemq.com', 'parking_app');

  int available = 4;
  int total = 4;
  double lastFee = 0;
  bool feePopupShown = false;

  @override
  void initState() {
    super.initState();
    connectToMqtt();
  }

  Future<void> connectToMqtt() async {
    client.port = 1883;
    client.keepAlivePeriod = 20;
    client.logging(on: false);

    client.onConnected = () {
      developer.log("MQTT Connected", name: 'com.example.myapp.mqtt');
      client.subscribe("parking/slots", MqttQos.atMostOnce);
      client.subscribe("parking/event", MqttQos.atMostOnce);
    };

    client.onDisconnected = () {
      developer.log("MQTT Disconnected", name: 'com.example.myapp.mqtt');
    };

    final MqttClientConnectionStatus? status;
    try {
      status = await client.connect();
    } catch (e, s) {
      developer.log("MQTT connection failed", name: 'com.example.myapp.mqtt', error: e, stackTrace: s);
      client.disconnect();
      return;
    }

    if (status == null || status.state != MqttConnectionState.connected) {
      developer.log(
        'MQTT connection failed to connect, status is ${status?.state}',
        name: 'com.example.myapp.mqtt',
      );
      client.disconnect();
      return;
    }

    client.updates!.listen((dynamic c) {
      if (!mounted) return;
      final MqttReceivedMessage message = c[0];
      final payload =
          (message.payload as MqttPublishMessage).payload.message;

      final jsonString = utf8.decode(payload);
      final data = json.decode(jsonString);

      if (message.topic == "parking/slots") {
        setState(() {
          available = data["available"];
          total = data["total"];
        });
      }

      if (message.topic == "parking/event") {
      /// ENTRY event
        if (data["type"] == "entry") {
          developer.log("Car Entered", name: 'com.example.myapp.parking');
        }

        /// EXIT event → show bill popup
        if (data["type"] == "exit") {
          double fee = data["fee"];
          showBillPopup(fee);
        }

        /// Entry denied (parking full)
        if (data["type"] == "entry_denied") {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Parking Full — Entry Blocked")),
          );
        }
      }
    });
  }

  void showBillPopup(double fee) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text("Parking Fee"),
          content: Text(
            "Total Amount: ₹${fee.toStringAsFixed(2)}",
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);

                initiateUPIPayment(fee);
                // Add Razorpay integration here
              },
              child: const Text("Pay Now"),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Smart Parking System"),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            /// Slot Count Card
            Card(
              elevation: 5,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(25),
                child: Column(
                  children: [
                    const Text(
                      "Available Slots",
                      style: TextStyle(
                          fontSize: 22, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      "$available / $total",
                      style: TextStyle(
                          fontSize: 40,
                          fontWeight: FontWeight.bold,
                          color: available == 0 ? Colors.red : Colors.green),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 30),

            /// Status message
            Text(
              available == 0 ? "PARKING FULL" : "SLOTS AVAILABLE",
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: available == 0 ? Colors.red : Colors.green,
              ),
            ),

            const SizedBox(height: 40),

            /// Simple Parking Visualization
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.all(10),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 15,
                    crossAxisSpacing: 15),
                itemCount: total,
                itemBuilder: (context, index) {
                  bool filled = index < (total - available);
                  return Container(
                    decoration: BoxDecoration(
                      color: filled ? Colors.red[300] : Colors.green[300],
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                        child: Text(
                      filled ? "Occupied" : "Free",
                      style:
                          const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    )),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
