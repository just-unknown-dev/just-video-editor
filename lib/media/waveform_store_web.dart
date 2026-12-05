import 'waveform_store.dart';

/// The web keeps waveforms for the session only.
Future<WaveformStore> openWaveformStore() async => MemoryWaveformStore();
