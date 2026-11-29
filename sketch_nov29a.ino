// Night Shift sock: dual MAX30102 on separate I2C buses + Phone Camera Relay
//   Bus 0 (Wire,  GPIO 21 SDA / 22 SCL): TEMP sensor, skin contact, core temp estimate
//   Bus 1 (Wire1, GPIO 25 SDA / 26 SCL): HR + SpO2 sensor
// Both sensors: VIN -> 3V3, GND -> GND
// Library: SparkFun MAX3010x Pulse and Proximity Sensor Library
//
// Endpoints:
//   /                          combined live dashboard + phone cam broadcast/view
//   /data.json                 everything (HR, SpO2, temp, IR detector, camera, health)
//   /oximeter                  plain text summary
//   /temp                      temperature only
//   /upload (POST)             receive JPEG frame from phone browser
//   /stream (GET)              MJPEG stream for another app on the same hotspot
//   /reset                     reset temperature baseline
//   /calibrate?ref=36.8        calibrate core temp against a reference thermometer
//   /uncalibrate               temp back to default offset
//   /calibrate_spo2?ref=98     calibrate SpO2 against a reference oximeter
//   /uncalibrate_spo2          SpO2 back to no offset
//   /ir (POST)                 updates from ESP32 #2
// Serial 115200: r = reset temp baseline, c36.8 = calibrate temp, s98 = calibrate SpO2

#include <WiFi.h>
#include <WebServer.h>
#include <Wire.h>
#include <Preferences.h>
#include "MAX30105.h"
#include "heartRate.h"

const char* ssid = "Thejas's S25 FE";
const char* password = "Spongebob";

// ---------- Pins ----------
#define TEMP_SDA 21
#define TEMP_SCL 22
#define HR_SDA   25
#define HR_SCL   26

WebServer server(80);
Preferences prefs;

MAX30105 tempSensor;   // Bus 0 (Wire)
MAX30105 hrSensor;     // Bus 1 (Wire1)
bool tempOk = false;
bool hrOk = false;

// =====================================================================
// Phone Camera Frame Relay (single pre-allocated buffer to avoid heap frag)
// =====================================================================
const size_t MAX_JPEG_BYTES = 32768; // 32 KB max per QVGA JPEG frame
uint8_t* camFrameBuf = nullptr;
size_t camFrameLen = 0;
uint32_t camFrameSeq = 0;
unsigned long lastCamUploadMs = 0;

// =====================================================================
// HR + SpO2 state (Bus 1)
// =====================================================================
const byte RATE_COUNT = 4;
byte bpmSamples[RATE_COUNT];
byte bpmIndex = 0;

long lastBeatTime = 0;
float currentBpm = 0.0;
float avgBpm = 0.0;
long latestIr = 0;
long latestRed = 0;
bool fingerDetected = false;
String statusText = "No finger detected";

// SpO2 signal processing (effective rate ~25 Hz: 100 Hz / sampleAverage 4)
const long  FINGER_IR_MIN     = 50000;
const float HR_DC_ALPHA       = 0.02f;
const float AC_LP_ALPHA       = 0.5f;
const int   SPO2_WINDOW       = 50;
const int   SETTLE_WINDOWS    = 2;
const float MIN_PERFUSION     = 0.0005f;
const float MAX_DC_DRIFT      = 0.05f;
const long  SATURATION_LEVEL  = 250000;
const int   R_HISTORY         = 5;
const int   MIN_GOOD_WINDOWS  = 3;
const int   MAX_REJECT_STREAK = 3;

float irDc = 0.0f, redDc = 0.0f;
float irAcLp = 0.0f, redAcLp = 0.0f;
float irAcSqSum = 0.0f, redAcSqSum = 0.0f;
float winDcMin = 0.0f, winDcMax = 0.0f;
int   sampleCounter = 0;
int   windowsSinceFinger = 0;
int   rejectStreak = 0;
float rHist[R_HISTORY];
int   rCount = 0, rIdx = 0;
float rawSpo2 = NAN;
bool  spo2Valid = false;
float perfusionIndex = 0.0f;
String spo2Quality = "no_finger";

// SpO2 calibration
float spo2Offset = 0.0f;
bool  spo2Calibrated = false;

// =====================================================================
// Remote IR / HW477 / HW490 state pushed by ESP32 #2
// =====================================================================
bool remoteIrDetected = false;
int remoteHw477Raw = 0;
int remoteHw490Raw = 0;
int remoteIrDigital = 0;
unsigned long lastRemoteIrUpdateMs = 0;

// =====================================================================
// Temperature state (Bus 0)
// =====================================================================
const float DEFAULT_CORE_OFFSET_C  = 5.5;
const long  CONTACT_IR_MIN         = 50000;
const unsigned long TEMP_EVERY_MS  = 2000;
const unsigned long WARMUP_MS      = 30000;
const float STABLE_RATE_C_PER_MIN  = 0.3;
const float EMA_ALPHA              = 0.3;
const float DELTA_WARN_C           = 0.8;
const int   BASELINE_SAMPLES       = 6;
const float CORE_LOW_C  = 36.0;
const float CORE_HIGH_C = 37.5;

float coreOffset = DEFAULT_CORE_OFFSET_C;
bool  calibrated = false;

enum TempState { NO_CONTACT, WARMING, BASELINING, TRACKING };
TempState tState = NO_CONTACT;

float rawTemp = NAN;
float skinTemp = NAN;
float prevSkin = NAN;
float ratePerMin = 0;
float baseline = NAN;
float baselineSum = 0;
int   baselineCount = 0;
unsigned long contactSince = 0;
unsigned long lastTempRead = 0;
long  tempIr = 0;

unsigned long lastSerialPrint = 0;

// =====================================================================
// Shared helpers
// =====================================================================
String numOrNull(bool ok, float v, int dp = 2) {
  return ok && !isnan(v) ? String(v, dp) : String("null");
}

bool camOnline() {
  return (lastCamUploadMs > 0) && (millis() - lastCamUploadMs < 3000);
}

// =====================================================================
// Temperature helpers
// =====================================================================
float coreTemp() { return skinTemp + coreOffset; }
bool tempShowing() { return tState == BASELINING || tState == TRACKING; }

const char* tempStateName(TempState s) {
  switch (s) {
    case NO_CONTACT: return "no_contact";
    case WARMING:    return "warming_up";
    case BASELINING: return "learning_baseline";
    case TRACKING:   return "tracking";
  }
  return "unknown";
}

const char* coreBand() {
  if (!tempShowing()) return "none";
  float c = coreTemp();
  if (c >= CORE_HIGH_C) return "high";
  if (c < CORE_LOW_C)   return "low";
  return "normal";
}

const char* trendFlag() {
  if (tState != TRACKING) return "none";
  float d = skinTemp - baseline;
  if (d >= DELTA_WARN_C)  return "warmer_than_usual";
  if (d <= -DELTA_WARN_C) return "cooler_than_usual";
  return "steady";
}

void resetTempTracking() {
  skinTemp = NAN; prevSkin = NAN; ratePerMin = 0;
  baseline = NAN; baselineSum = 0; baselineCount = 0;
}

void forceRebaseline() {
  resetTempTracking();
  if (tempIr > CONTACT_IR_MIN) {
    tState = WARMING;
    contactSince = millis() - WARMUP_MS;
  } else {
    tState = NO_CONTACT;
  }
}

void saveCalibration() {
  prefs.putFloat("offset", coreOffset);
  prefs.putBool("cal", calibrated);
  prefs.putFloat("spo2off", spo2Offset);
  prefs.putBool("spo2cal", spo2Calibrated);
}

bool calibrateTo(float ref) {
  if (isnan(skinTemp) || ref < 34.0 || ref > 42.0) return false;
  coreOffset = ref - skinTemp;
  calibrated = true;
  saveCalibration();
  Serial.printf(">> Temp calibrated: ref %.2f, skin %.2f, offset %+.2f\n", ref, skinTemp, coreOffset);
  return true;
}

// =====================================================================
// SpO2 helpers
// =====================================================================
float displaySpo2() { return constrain(rawSpo2 + spo2Offset, 0.0f, 100.0f); }

bool calibrateSpo2To(float ref) {
  if (!spo2Valid || isnan(rawSpo2) || ref < 90.0f || ref > 100.0f) return false;
  spo2Offset = ref - rawSpo2;
  spo2Calibrated = true;
  saveCalibration();
  Serial.printf(">> SpO2 calibrated: ref %.1f, raw %.1f, offset %+.1f\n", ref, rawSpo2, spo2Offset);
  return true;
}

void resetSpo2() {
  irDc = redDc = 0.0f;
  irAcLp = redAcLp = 0.0f;
  irAcSqSum = redAcSqSum = 0.0f;
  sampleCounter = 0;
  windowsSinceFinger = 0;
  rejectStreak = 0;
  rCount = rIdx = 0;
  rawSpo2 = NAN;
  spo2Valid = false;
  perfusionIndex = 0.0f;
}

float medianR() {
  float tmp[R_HISTORY];
  int n = rCount;
  for (int i = 0; i < n; i++) tmp[i] = rHist[i];
  for (int i = 1; i < n; i++) {
    float k = tmp[i]; int j = i - 1;
    while (j >= 0 && tmp[j] > k) { tmp[j + 1] = tmp[j]; j--; }
    tmp[j + 1] = k;
  }
  return (n % 2) ? tmp[n / 2] : 0.5f * (tmp[n / 2 - 1] + tmp[n / 2]);
}

void rejectWindow(const char* reason) {
  spo2Quality = reason;
  if (++rejectStreak >= MAX_REJECT_STREAK) {
    spo2Valid = false;
    rawSpo2 = NAN;
    rCount = rIdx = 0;
  }
}

void evaluateSpo2Window() {
  float irRms  = sqrt(irAcSqSum / sampleCounter);
  float redRms = sqrt(redAcSqSum / sampleCounter);
  float drift  = (irDc > 1.0f) ? (winDcMax - winDcMin) / irDc : 1.0f;
  perfusionIndex = (irDc > 1.0f) ? irRms / irDc : 0.0f;

  if (windowsSinceFinger++ < SETTLE_WINDOWS) { spo2Quality = "settling"; return; }

  if (latestIr > SATURATION_LEVEL || latestRed > SATURATION_LEVEL) { rejectWindow("saturated"); return; }
  if (drift > MAX_DC_DRIFT)                 { rejectWindow("motion"); return; }
  if (perfusionIndex < MIN_PERFUSION)       { rejectWindow("weak_signal"); return; }
  if (redDc < 1.0f || redRms <= 0.0f)       { rejectWindow("weak_signal"); return; }

  float R = (redRms / redDc) / (irRms / irDc);
  if (R < 0.2f || R > 2.0f)                 { rejectWindow("noisy"); return; }

  rejectStreak = 0;
  rHist[rIdx] = R;
  rIdx = (rIdx + 1) % R_HISTORY;
  if (rCount < R_HISTORY) rCount++;

  if (rCount < MIN_GOOD_WINDOWS) { spo2Quality = "settling"; return; }

  float est = 110.0f - 25.0f * medianR();
  est = constrain(est, 50.0f, 100.0f);
  rawSpo2 = isnan(rawSpo2) ? est : 0.6f * rawSpo2 + 0.4f * est;
  spo2Valid = true;
  spo2Quality = "good";
}

// =====================================================================
// HR status + summaries
// =====================================================================
void updateStatusText() {
  if (!hrOk) {
    statusText = "HR sensor offline";
  } else if (!fingerDetected) {
    statusText = "No finger detected";
  } else if (avgBpm <= 0) {
    statusText = "Measuring pulse...";
  } else if (spo2Valid && displaySpo2() < 95.0f) {
    statusText = "Low SpO2 (<95%)";
  } else if (avgBpm < 50.0f) {
    statusText = "Low Heart Rate (<50 BPM)";
  } else if (avgBpm > 120.0f) {
    statusText = "High Heart Rate (>120 BPM)";
  } else if (!spo2Valid) {
    statusText = "Measuring SpO2 (" + spo2Quality + ")";
  } else {
    statusText = "Normal";
  }
}

String buildReadingSummary() {
  bool remoteOnline = (millis() - lastRemoteIrUpdateMs < 5000);
  String line = "Finger: ";
  line += (fingerDetected ? "YES" : "NO");
  line += " | SpO2: ";
  line += (spo2Valid ? String(displaySpo2(), 1) + "% (raw " + String(rawSpo2, 1) + ")" : "--");
  line += (spo2Calibrated ? "" : " (uncal)");
  line += " [" + spo2Quality + " PI=" + String(perfusionIndex * 100.0f, 2) + "%]";
  line += " | BPM: ";
  line += ((fingerDetected && avgBpm > 0) ? String(avgBpm, 1) : "--");
  line += " | Temp[" + String(tempStateName(tState)) + "]: ";
  line += (tempShowing() ? String(coreTemp(), 1) + "C core / " + String(skinTemp, 1) + "C skin" : "--");
  line += (calibrated ? "" : " (uncal)");
  line += " | TempIR: " + String(tempIr) + " HrIR: " + String(latestIr) + " HrRed: " + String(latestRed);
  line += " | IR_Det: " + String(remoteIrDetected ? "YES" : "NO");
  line += " | ESP2: " + String(remoteOnline ? "ONLINE" : "STALE");
  line += " | Cam: " + String(camOnline() ? "LIVE" : "OFF");
  line += " | Status: " + statusText;
  return line;
}

String buildTempJson() {
  bool show = tempShowing();
  bool tracking = (tState == TRACKING);
  String j = "{";
  j += "\"sensor_ok\":" + String(tempOk ? "true" : "false") + ",";
  j += "\"state\":\"" + String(tempStateName(tState)) + "\",";
  j += "\"core_est_c\":" + numOrNull(show, coreTemp(), 1) + ",";
  j += "\"core_band\":\"" + String(coreBand()) + "\",";
  j += "\"skin_c\":" + numOrNull(show, skinTemp) + ",";
  j += "\"calibrated\":" + String(calibrated ? "true" : "false") + ",";
  j += "\"offset_c\":" + String(coreOffset, 2) + ",";
  j += "\"delta_c\":" + numOrNull(tracking, skinTemp - baseline) + ",";
  j += "\"trend\":\"" + String(trendFlag()) + "\",";
  j += "\"rate_c_per_min\":" + String(ratePerMin, 3) + ",";
  j += "\"contact_ir\":" + String(tempIr) + ",";
  j += "\"raw_c\":" + numOrNull(true, rawTemp) + ",";
  j += "\"source\":\"max30102_die\"";
  j += "}";
  return j;
}

String buildJsonPayload() {
  bool remoteOnline = (millis() - lastRemoteIrUpdateMs < 5000);
  unsigned long camAge = (lastCamUploadMs > 0) ? (millis() - lastCamUploadMs) : 0;
  String json = "{";
  json += "\"sensors\":{";
  json += "\"temp_ok\":" + String(tempOk ? "true" : "false") + ",";
  json += "\"hr_ok\":" + String(hrOk ? "true" : "false");
  json += "},";
  json += "\"finger_detected\":" + String(fingerDetected ? "true" : "false") + ",";
  json += "\"ir\":" + String(latestIr) + ",";
  json += "\"red\":" + String(latestRed) + ",";
  json += "\"bpm\":" + String(avgBpm, 1) + ",";
  json += "\"spo2\":" + numOrNull(spo2Valid, displaySpo2(), 1) + ",";
  json += "\"spo2_raw\":" + numOrNull(spo2Valid, rawSpo2, 1) + ",";
  json += "\"spo2_calibrated\":" + String(spo2Calibrated ? "true" : "false") + ",";
  json += "\"spo2_offset\":" + String(spo2Offset, 1) + ",";
  json += "\"spo2_quality\":\"" + spo2Quality + "\",";
  json += "\"perfusion_index_pct\":" + String(perfusionIndex * 100.0f, 3) + ",";
  json += "\"status\":\"" + statusText + "\",";
  json += "\"temperature\":" + buildTempJson() + ",";
  json += "\"ir_detector\":{";
  json += "\"online\":" + String(remoteOnline ? "true" : "false") + ",";
  json += "\"detected\":" + String(remoteIrDetected ? "true" : "false") + ",";
  json += "\"digital\":" + String(remoteIrDigital) + ",";
  json += "\"hw477_raw\":" + String(remoteHw477Raw) + ",";
  json += "\"hw490_raw\":" + String(remoteHw490Raw) + ",";
  json += "\"age_ms\":" + String(millis() - lastRemoteIrUpdateMs);
  json += "},";
  json += "\"camera\":{";
  json += "\"online\":" + String(camOnline() ? "true" : "false") + ",";
  json += "\"frame_seq\":" + String(camFrameSeq) + ",";
  json += "\"frame_bytes\":" + String(camFrameLen) + ",";
  json += "\"age_ms\":" + String(camAge) + ",";
  json += "\"stream_path\":\"/stream\"";
  json += "},";
  json += "\"uptime_ms\":" + String(millis());
  json += "}";
  return json;
}

// =====================================================================
// ESP32 #2 POST parsing
// =====================================================================
int extractIntField(const String& body, const String& key, int fallback) {
  String pattern = "\"" + key + "\":";
  int idx = body.indexOf(pattern);
  if (idx < 0) return fallback;
  int start = idx + pattern.length();
  while (start < (int)body.length() && (body[start] == ' ' || body[start] == '"')) start++;
  int end = start;
  while (end < (int)body.length() && (isDigit(body[end]) || body[end] == '-')) end++;
  if (end <= start) return fallback;
  return body.substring(start, end).toInt();
}

bool extractBoolField(const String& body, const String& key, bool fallback) {
  String pattern = "\"" + key + "\":";
  int idx = body.indexOf(pattern);
  if (idx < 0) return fallback;
  int start = idx + pattern.length();
  while (start < (int)body.length() && body[start] == ' ') start++;
  if (body.startsWith("true", start)) return true;
  if (body.startsWith("false", start)) return false;
  if (body.startsWith("1", start)) return true;
  if (body.startsWith("0", start)) return false;
  return fallback;
}

// =====================================================================
// HTTP handlers
// =====================================================================
void cors() { server.sendHeader("Access-Control-Allow-Origin", "*"); }

void handleUploadPost() {
  cors();
  HTTPUpload& upload = server.upload();
  static size_t pendingLen = 0;
  static bool dropOversize = false;

  if (upload.status == UPLOAD_FILE_START) {
    pendingLen = 0;
    dropOversize = false;
  } else if (upload.status == UPLOAD_FILE_WRITE) {
    if (!dropOversize && camFrameBuf != nullptr) {
      if (pendingLen + upload.currentSize <= MAX_JPEG_BYTES) {
        memcpy(camFrameBuf + pendingLen, upload.buf, upload.currentSize);
        pendingLen += upload.currentSize;
      } else {
        dropOversize = true;
      }
    }
  } else if (upload.status == UPLOAD_FILE_END) {
    if (!dropOversize && pendingLen > 0) {
      camFrameLen = pendingLen;
      camFrameSeq++;
      lastCamUploadMs = millis();
    }
  }

  if (server.method() == HTTP_POST && server.uri() == "/upload" && upload.totalSize == 0 && server.hasArg("plain")) {
    String raw = server.arg("plain");
    if (camFrameBuf != nullptr && raw.length() > 0 && raw.length() <= MAX_JPEG_BYTES) {
      memcpy(camFrameBuf, raw.c_str(), raw.length());
      camFrameLen = raw.length();
      camFrameSeq++;
      lastCamUploadMs = millis();
    }
  }
}

void handleUploadDone() {
  cors();
  if (camFrameLen == 0) {
    server.send(400, "application/json", "{\"ok\":false,\"error\":\"empty or oversize frame\"}");
    return;
  }
  server.send(200, "application/json", "{\"ok\":true,\"seq\":" + String(camFrameSeq) + "}");
}

void handleMjpegStream() {
  cors();
  WiFiClient client = server.client();
  if (!client.connected()) return;

  client.println("HTTP/1.1 200 OK");
  client.println("Content-Type: multipart/x-mixed-replace; boundary=frame");
  client.println("Cache-Control: no-cache");
  client.println("Connection: close");
  client.println();

  uint32_t lastSentSeq = 0;
  unsigned long lastLoopMs = millis();

  while (client.connected()) {
    server.handleClient();
    loopHr();
    loopTemp();

    if (camFrameSeq != lastSentSeq && camFrameLen > 0 && camFrameBuf != nullptr) {
      lastSentSeq = camFrameSeq;
      client.print("--frame\r\nContent-Type: image/jpeg\r\nContent-Length: ");
      client.print(camFrameLen);
      client.print("\r\n\r\n");
      client.write(camFrameBuf, camFrameLen);
      client.print("\r\n");
      lastLoopMs = millis();
    } else if (millis() - lastLoopMs > 2000) {
      break;
    }
    delay(20);
  }
}

void handleIrPost() {
  if (!server.hasArg("plain")) {
    server.send(400, "application/json", "{\"error\":\"missing body\"}");
    return;
  }
  String body = server.arg("plain");
  remoteIrDetected = extractBoolField(body, "ir_detected", remoteIrDetected);
  remoteIrDigital = extractIntField(body, "ir_digital", remoteIrDigital);
  remoteHw477Raw = extractIntField(body, "hw477_raw", remoteHw477Raw);
  remoteHw490Raw = extractIntField(body, "hw490_raw", remoteHw490Raw);
  lastRemoteIrUpdateMs = millis();
  cors();
  server.send(200, "application/json", "{\"ok\":true}");
}

void handleDataJson()     { cors(); server.send(200, "application/json", buildJsonPayload()); }
void handleTemp()         { cors(); server.send(200, "application/json", buildTempJson()); }
void handleOximeterText() { server.send(200, "text/plain", buildReadingSummary()); }

void handleReset() {
  forceRebaseline();
  cors();
  server.send(200, "application/json", "{\"ok\":true}");
}

void handleCalibrate() {
  cors();
  if (!server.hasArg("ref")) {
    server.send(400, "application/json", "{\"ok\":false,\"error\":\"missing ref\"}");
    return;
  }
  if (!calibrateTo(server.arg("ref").toFloat())) {
    server.send(400, "application/json",
      "{\"ok\":false,\"error\":\"need skin contact and ref between 34 and 42\"}");
    return;
  }
  server.send(200, "application/json",
    "{\"ok\":true,\"offset_c\":" + String(coreOffset, 2) + "}");
}

void handleUncalibrate() {
  coreOffset = DEFAULT_CORE_OFFSET_C;
  calibrated = false;
  saveCalibration();
  cors();
  server.send(200, "application/json", "{\"ok\":true}");
}

void handleCalibrateSpo2() {
  cors();
  if (!server.hasArg("ref")) {
    server.send(400, "application/json", "{\"ok\":false,\"error\":\"missing ref\"}");
    return;
  }
  if (!calibrateSpo2To(server.arg("ref").toFloat())) {
    server.send(400, "application/json",
      "{\"ok\":false,\"error\":\"need a good SpO2 signal and ref between 90 and 100\"}");
    return;
  }
  server.send(200, "application/json",
    "{\"ok\":true,\"offset\":" + String(spo2Offset, 1) + "}");
}

void handleUncalibrateSpo2() {
  spo2Offset = 0.0f;
  spo2Calibrated = false;
  saveCalibration();
  cors();
  server.send(200, "application/json", "{\"ok\":true}");
}

const char PAGE[] PROGMEM = R"HTML(
<!DOCTYPE html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Night Shift Sock</title>
<style>
body{margin:0;font-family:-apple-system,system-ui,sans-serif;background:#111318;color:#fff;padding:20px}
h1{font-size:20px;margin:0 0 4px}
.meta{color:#9aa0aa;font-size:13px;margin-bottom:16px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:12px;max-width:720px}
.card{background:#1a1d24;border-radius:18px;padding:16px}
.wide{grid-column:1/-1}
.lbl{color:#9aa0aa;font-size:13px;display:flex;justify-content:space-between;align-items:center}
.val{font-size:32px;font-weight:600;margin-top:6px}
.val small{font-size:14px;color:#9aa0aa}
.big{font-size:56px;font-weight:600;margin-top:4px;transition:color .3s}
.big small{font-size:20px;color:#9aa0aa}
.sub{color:#9aa0aa;font-size:13px;margin-top:4px}
.tag{border:1px solid;border-radius:6px;padding:1px 6px;font-size:11px;font-weight:700}
.row{display:flex;justify-content:space-between;color:#9aa0aa;font-size:13px;margin-top:6px}
.ok{color:#3fae6a}.bad{color:#e0703a}
.cal{display:flex;gap:8px;margin-top:14px;flex-wrap:wrap}
button,input{font-size:15px;border:0;border-radius:12px;padding:12px}
button{background:#2a2f3a;color:#fff;cursor:pointer}
.cal input{flex:1;min-width:120px;background:#111318;color:#fff}
.msg{color:#9aa0aa;font-size:13px;margin-top:8px;min-height:16px}
canvas{width:100%;height:50px;margin-top:10px}
video,img.cam{width:100%;max-width:480px;border-radius:12px;background:#0d0f13;margin-top:10px;display:block}
</style></head><body>
<h1>Night Shift Sock</h1>
<div class="meta">Temp sensor: <b id="tok">-</b> &middot; HR sensor: <b id="hok">-</b> &middot; ESP32 #2: <b id="link">-</b> &middot; Phone cam: <b id="clink">-</b></div>
<div class="grid">
 <div class="card wide">
  <div class="lbl">Phone camera bridge <span>Stream: <code id="surl">/stream</code></span></div>
  <div class="cal">
   <button onclick="startCam()">Start Phone Broadcast</button>
   <button onclick="stopCam()">Stop</button>
  </div>
  <div class="msg" id="cmsg">Tap Start on the phone to push frames to /upload, or view /stream in another app.</div>
  <video id="pv" autoplay playsinline muted style="display:none"></video>
  <canvas id="cap" width="320" height="240" style="display:none"></canvas>
  <img id="rv" class="cam" src="/stream" alt="Live MJPEG relay">
 </div>
 <div class="card wide">
  <div class="lbl">Core temp (est.) <span class="tag" id="tag">-</span></div>
  <div class="big" id="t">--<small> °C</small></div>
  <div class="sub" id="band">-</div>
  <div class="row"><span>Skin contact</span><span id="skin">-</span></div>
  <div class="row"><span>Trend vs baseline</span><span id="d">-</span></div>
  <div class="row"><span>State</span><span id="ts">-</span></div>
  <div class="row"><span>Offset</span><span id="o">-</span></div>
  <canvas id="c" width="680" height="50"></canvas>
  <div class="cal">
   <input id="ref" type="number" step="0.1" placeholder="Thermometer °C">
   <button onclick="cal()">Calibrate</button>
   <button onclick="fetch('/reset')">Reset</button>
  </div>
  <div class="msg" id="msg"></div>
 </div>
 <div class="card wide">
  <div class="lbl">SpO2 <span class="tag" id="stag">-</span></div>
  <div class="big" id="spo2">--<small> %</small></div>
  <div class="sub" id="sq">-</div>
  <div class="row"><span>Raw estimate</span><span id="sraw">-</span></div>
  <div class="row"><span>Offset</span><span id="soff">-</span></div>
  <div class="row"><span>Perfusion index</span><span id="pi">-</span></div>
  <div class="cal">
   <input id="sref" type="number" step="1" placeholder="Reference oximeter %">
   <button onclick="calS()">Calibrate</button>
  </div>
  <div class="msg" id="smsg"></div>
 </div>
 <div class="card"><div class="lbl">Heart rate</div><div class="val" id="bpm">--<small> BPM</small></div></div>
 <div class="card"><div class="lbl">Status</div><div class="val" style="font-size:18px" id="status">-</div></div>
 <div class="card"><div class="lbl">IR detector</div><div class="val" style="font-size:20px" id="irdet">-</div>
  <div class="sub" id="irraw">HW477: -- | HW490: --</div></div>
 <div class="card wide"><div class="lbl">Raw signals (bus check)</div>
  <div class="row"><span>Temp sensor IR (bus 0)</span><span id="tir">-</span></div>
  <div class="row"><span>HR sensor IR / Red (bus 1)</span><span id="hir">-</span></div></div>
</div>
<script>
const hist=[];const ctx=document.getElementById('c').getContext('2d');
const labels={no_contact:'No contact',warming_up:'Warming up',learning_baseline:'Learning baseline',tracking:'Tracking'};
const bands={none:['-','#9aa0aa','#fff'],normal:['Normal','#3fae6a','#fff'],
 high:['High, check with a thermometer','#e0703a','#e0703a'],low:['Low, check with a thermometer','#4a8fd9','#4a8fd9']};
const trends={none:'-',steady:'Steady',warmer_than_usual:'Warmer than usual',cooler_than_usual:'Cooler than usual'};
const quality={good:['Good signal','#3fae6a'],settling:['Settling, hold still','#9aa0aa'],motion:['Movement detected','#f5b942'],
 weak_signal:['Weak signal, adjust contact','#f5b942'],saturated:['Too bright, saturated','#f5b942'],
 noisy:['Noisy signal','#f5b942'],no_finger:['No contact','#9aa0aa']};
const $=id=>document.getElementById(id);
$('surl').textContent=location.origin+'/stream';

let mediaStream=null,camTimer=null,sending=false;
const pv=$('pv'),cap=$('cap'),cctx=cap.getContext('2d');
async function startCam(){
 if(camTimer)return;
 try{
  mediaStream=await navigator.mediaDevices.getUserMedia({video:{facingMode:'environment',width:320,height:240},audio:false});
  pv.srcObject=mediaStream;pv.style.display='block';
  $('cmsg').textContent='Broadcasting JPEG frames to /upload...';
  camTimer=setInterval(pushFrame,120);
 }catch(e){$('cmsg').textContent='Camera blocked: '+e.message;}
}
function stopCam(){
 if(camTimer){clearInterval(camTimer);camTimer=null;}
 if(mediaStream){mediaStream.getTracks().forEach(t=>t.stop());mediaStream=null;}
 pv.style.display='none';
 $('cmsg').textContent='Broadcast stopped.';
}
function pushFrame(){
 if(sending||!mediaStream||pv.readyState<2)return;
 sending=true;
 cctx.drawImage(pv,0,0,cap.width,cap.height);
 cap.toBlob(async blob=>{
  try{
   if(blob){
    const fd=new FormData();fd.append('frame',blob,'frame.jpg');
    await fetch('/upload',{method:'POST',body:fd});
   }
  }catch(_){}
  sending=false;
 },'image/jpeg',0.55);
}

function okTxt(el,ok,a,b){el.textContent=ok?a:b;el.className=ok?'ok':'bad';}
function setTag(el,cal){el.textContent=cal?'CALIBRATED':'UNCALIBRATED';el.style.color=el.style.borderColor=cal?'#3fae6a':'#f5b942';}
function sgn(v,dp){return (v>=0?'+':'')+v.toFixed(dp);}
function draw(){ctx.clearRect(0,0,680,50);if(hist.length<2)return;
 const mn=Math.min(...hist)-0.1,mx=Math.max(...hist)+0.1;ctx.beginPath();
 hist.forEach((v,i)=>{const x=680*i/(hist.length-1),y=50*(1-(v-mn)/(mx-mn));i?ctx.lineTo(x,y):ctx.moveTo(x,y)});
 ctx.strokeStyle='#ffffff88';ctx.lineWidth=2;ctx.stroke();}
async function cal(){const v=$('ref').value;if(!v){$('msg').textContent='Enter a thermometer reading first';return;}
 const j=await (await fetch('/calibrate?ref='+encodeURIComponent(v))).json();
 $('msg').textContent=j.ok?('Calibrated, offset '+sgn(j.offset_c,2)+' °C'):j.error;}
async function calS(){const v=$('sref').value;if(!v){$('smsg').textContent='Enter the reference oximeter reading first';return;}
 const j=await (await fetch('/calibrate_spo2?ref='+encodeURIComponent(v))).json();
 $('smsg').textContent=j.ok?('Calibrated, offset '+sgn(j.offset,1)+' %'):j.error;}
async function tick(){try{const d=await (await fetch('/data.json')).json();
 okTxt($('tok'),d.sensors.temp_ok,'OK','OFFLINE');okTxt($('hok'),d.sensors.hr_ok,'OK','OFFLINE');
 const ir=d.ir_detector||{};okTxt($('link'),ir.online,'Connected','No data');
 const cm=d.camera||{};okTxt($('clink'),cm.online,'LIVE','OFF');
 $('bpm').firstChild.nodeValue=d.finger_detected&&d.bpm>0?d.bpm.toFixed(0):'--';
 $('spo2').firstChild.nodeValue=d.spo2==null?'--':d.spo2.toFixed(0);
 setTag($('stag'),d.spo2_calibrated);
 const q=quality[d.spo2_quality]||[d.spo2_quality,'#9aa0aa'];$('sq').textContent=q[0];$('sq').style.color=q[1];
 $('sraw').textContent=d.spo2_raw==null?'-':d.spo2_raw.toFixed(1)+' %';
 $('soff').textContent=sgn(d.spo2_offset,1)+' %';
 $('pi').textContent=d.perfusion_index_pct.toFixed(2)+' %';
 $('status').textContent=d.status;
 $('irdet').textContent=ir.detected?'TRIGGERED':'Clear';
 $('irraw').textContent='HW477: '+(ir.hw477_raw??'--')+' | HW490: '+(ir.hw490_raw??'--');
 const t=d.temperature;
 $('t').firstChild.nodeValue=t.core_est_c==null?'--':t.core_est_c.toFixed(1);
 const b=bands[t.core_band]||bands.none;$('band').textContent=b[0];$('band').style.color=b[1];$('t').style.color=b[2];
 setTag($('tag'),t.calibrated);
 $('skin').textContent=t.skin_c==null?'-':t.skin_c.toFixed(1)+' °C';
 $('d').textContent=t.delta_c==null?(trends[t.trend]||'-'):trends[t.trend]+' ('+sgn(t.delta_c,2)+')';
 $('ts').textContent=labels[t.state]||t.state;
 $('o').textContent=sgn(t.offset_c,2)+' °C';
 $('tir').textContent=t.contact_ir;$('hir').textContent=d.ir+' / '+d.red;
 if(t.core_est_c!=null){hist.push(t.core_est_c);if(hist.length>60)hist.shift();}else{hist.length=0;}
 draw();}catch(e){}}
setInterval(tick,1000);tick();
</script></body></html>
)HTML";

void handleRoot() { server.send_P(200, "text/html", PAGE); }

// =====================================================================
// Sensor setup
// =====================================================================
void setupHrSensor() {
  Wire1.begin(HR_SDA, HR_SCL);
  hrOk = hrSensor.begin(Wire1, I2C_SPEED_FAST);
  if (!hrOk) {
    Serial.println("HR sensor (Wire1, GPIO 25/26): NOT FOUND");
    return;
  }
  byte ledBrightness = 0x1F;
  byte sampleAverage = 4;
  byte ledMode = 2;       // Red + IR
  int sampleRate = 100;
  int pulseWidth = 411;
  int adcRange = 4096;
  hrSensor.setup(ledBrightness, sampleAverage, ledMode, sampleRate, pulseWidth, adcRange);
  hrSensor.setPulseAmplitudeRed(0x1F);
  hrSensor.setPulseAmplitudeIR(0x1F);
  hrSensor.setPulseAmplitudeGreen(0);
  Serial.println("HR sensor (Wire1, GPIO 25/26): OK");
}

void setupTempSensor() {
  Wire.begin(TEMP_SDA, TEMP_SCL);
  tempOk = tempSensor.begin(Wire, I2C_SPEED_FAST);
  if (!tempOk) {
    Serial.println("Temp sensor (Wire, GPIO 21/22): NOT FOUND");
    return;
  }
  tempSensor.setup();
  tempSensor.enableDIETEMPRDY();
  Serial.println("Temp sensor (Wire, GPIO 21/22): OK");
}

// =====================================================================
// Loops
// =====================================================================
void loopHr() {
  if (!hrOk) return;
  hrSensor.check();
  while (hrSensor.available()) {
    latestIr = hrSensor.getFIFOIR();
    latestRed = hrSensor.getFIFORed();
    hrSensor.nextSample();

    bool nowFinger = (latestIr > FINGER_IR_MIN);
    if (!nowFinger) {
      if (fingerDetected) resetSpo2();
      fingerDetected = false;
      currentBpm = 0.0;
      avgBpm = 0.0;
      spo2Quality = "no_finger";
      continue;
    }
    fingerDetected = true;

    // ---- Heart rate ----
    if (checkForBeat(latestIr)) {
      long delta = millis() - lastBeatTime;
      lastBeatTime = millis();
      if (delta > 300 && delta < 1500) {
        float instantBpm = 60.0f / (delta / 1000.0f);
        if (instantBpm >= 45.0f && instantBpm <= 180.0f) {
          currentBpm = instantBpm;
          bpmSamples[bpmIndex++] = (byte)currentBpm;
          bpmIndex %= RATE_COUNT;
          int sum = 0, count = 0;
          for (byte i = 0; i < RATE_COUNT; i++) {
            if (bpmSamples[i] > 0) { sum += bpmSamples[i]; count++; }
          }
          if (count > 0) avgBpm = (float)sum / count;
        }
      }
    }

    // ---- SpO2 ----
    if (irDc == 0.0f)  irDc  = (float)latestIr;
    if (redDc == 0.0f) redDc = (float)latestRed;
    irDc  = (1.0f - HR_DC_ALPHA) * irDc  + HR_DC_ALPHA * (float)latestIr;
    redDc = (1.0f - HR_DC_ALPHA) * redDc + HR_DC_ALPHA * (float)latestRed;

    irAcLp  = (1.0f - AC_LP_ALPHA) * irAcLp  + AC_LP_ALPHA * ((float)latestIr  - irDc);
    redAcLp = (1.0f - AC_LP_ALPHA) * redAcLp + AC_LP_ALPHA * ((float)latestRed - redDc);

    if (sampleCounter == 0) { winDcMin = winDcMax = irDc; }
    else { if (irDc < winDcMin) winDcMin = irDc; if (irDc > winDcMax) winDcMax = irDc; }

    irAcSqSum  += irAcLp * irAcLp;
    redAcSqSum += redAcLp * redAcLp;
    sampleCounter++;

    if (sampleCounter >= SPO2_WINDOW) {
      evaluateSpo2Window();
      irAcSqSum = redAcSqSum = 0.0f;
      sampleCounter = 0;
    }
  }
}

void loopTemp() {
  if (!tempOk) return;

  tempSensor.check();
  while (tempSensor.available()) {
    tempIr = tempSensor.getFIFOIR();
    tempSensor.nextSample();
  }

  bool contact = tempIr > CONTACT_IR_MIN;
  if (!contact) {
    if (tState != NO_CONTACT) {
      tState = NO_CONTACT;
      resetTempTracking();
      Serial.printf(">> Temp contact lost (IR=%ld)\n", tempIr);
    }
    return;
  }

  if (tState == NO_CONTACT) {
    tState = WARMING;
    contactSince = millis();
    Serial.println(">> Temp contact detected, warming up");
  }

  if (millis() - lastTempRead < TEMP_EVERY_MS) return;
  lastTempRead = millis();

  float t = tempSensor.readTemperature();
  if (t < 0 || t > 50) return;
  rawTemp = t;

  prevSkin = skinTemp;
  skinTemp = isnan(skinTemp) ? t : EMA_ALPHA * t + (1 - EMA_ALPHA) * skinTemp;
  if (!isnan(prevSkin)) ratePerMin = (skinTemp - prevSkin) * (60000.0 / TEMP_EVERY_MS);

  switch (tState) {
    case WARMING:
      if (millis() - contactSince > WARMUP_MS && fabs(ratePerMin) < STABLE_RATE_C_PER_MIN) {
        tState = BASELINING;
        Serial.println(">> Temp stable, learning baseline");
      }
      break;
    case BASELINING:
      baselineSum += skinTemp;
      if (++baselineCount >= BASELINE_SAMPLES) {
        baseline = baselineSum / baselineCount;
        tState = TRACKING;
        Serial.printf(">> Baseline set: %.2f C skin\n", baseline);
      }
      break;
    default: break;
  }
}

void handleSerial() {
  if (!Serial.available()) return;
  String line = Serial.readStringUntil('\n');
  line.trim();
  if (line == "r") {
    forceRebaseline();
    Serial.println(">> Baseline reset");
  } else if (line.startsWith("c")) {
    if (!calibrateTo(line.substring(1).toFloat()))
      Serial.println(">> Temp calibrate failed: need contact and ref 34-42, e.g. c36.8");
  } else if (line.startsWith("s")) {
    if (!calibrateSpo2To(line.substring(1).toFloat()))
      Serial.println(">> SpO2 calibrate failed: need good signal and ref 90-100, e.g. s98");
  }
}

// =====================================================================
// Main
// =====================================================================
void setup() {
  Serial.begin(115200);
  delay(500);

  camFrameBuf = (uint8_t*)malloc(MAX_JPEG_BYTES);
  if (!camFrameBuf) {
    Serial.println("Warning: could not allocate camera frame buffer");
  }

  prefs.begin("nightshift", false);
  coreOffset     = prefs.getFloat("offset", DEFAULT_CORE_OFFSET_C);
  calibrated     = prefs.getBool("cal", false);
  spo2Offset     = prefs.getFloat("spo2off", 0.0f);
  spo2Calibrated = prefs.getBool("spo2cal", false);
  Serial.printf("Core offset %+.2f C (%s), SpO2 offset %+.1f (%s)\n",
    coreOffset, calibrated ? "calibrated" : "default",
    spo2Offset, spo2Calibrated ? "calibrated" : "none");

  setupTempSensor();
  setupHrSensor();
  Serial.printf("Bus check: temp=%s hr=%s\n", tempOk ? "OK" : "FAIL", hrOk ? "OK" : "FAIL");

  WiFi.begin(ssid, password);
  WiFi.setSleep(false);
  Serial.print("Connecting to Wi-Fi");
  while (WiFi.status() != WL_CONNECTED) { delay(500); Serial.print("."); }
  Serial.print("\nESP32 #1 connected. Open: http://");
  Serial.println(WiFi.localIP());

  server.on("/", handleRoot);
  server.on("/data.json", handleDataJson);
  server.on("/temp", handleTemp);
  server.on("/oximeter", handleOximeterText);
  server.on("/reset", handleReset);
  server.on("/calibrate", handleCalibrate);
  server.on("/uncalibrate", handleUncalibrate);
  server.on("/calibrate_spo2", handleCalibrateSpo2);
  server.on("/uncalibrate_spo2", handleUncalibrateSpo2);
  server.on("/ir", HTTP_POST, handleIrPost);
  server.on("/upload", HTTP_POST, handleUploadDone, handleUploadPost);
  server.on("/stream", HTTP_GET, handleMjpegStream);
  server.begin();
}

void loop() {
  server.handleClient();
  handleSerial();

  loopHr();
  loopTemp();
  updateStatusText();

  if (millis() - lastSerialPrint >= 1000) {
    lastSerialPrint = millis();
    Serial.println(buildReadingSummary());
  }
}