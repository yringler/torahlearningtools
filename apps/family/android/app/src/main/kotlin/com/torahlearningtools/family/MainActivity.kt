package com.torahlearningtools.family

import com.ryanheise.audioservice.AudioServiceActivity

// AudioServiceActivity (a FlutterActivity) shares the Flutter engine with audio_service's media service, so the
// native player keeps running with the screen off (docs/family-app/02-technical.md §3.6).
class MainActivity : AudioServiceActivity()
