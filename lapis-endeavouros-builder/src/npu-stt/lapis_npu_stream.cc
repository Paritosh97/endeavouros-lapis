#include <poll.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#include <cerrno>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string>
#include <vector>

#include "sherpa-onnx/csrc/online-recognizer.h"
#include "sherpa-onnx/csrc/parse-options.h"

namespace {

volatile sig_atomic_t g_stop = 0;

void HandleStopSignal(int) { g_stop = 1; }

constexpr int32_t kSampleRate = 16000;
constexpr size_t kChunkSamples = 800;  // 50 ms chunks for low-latency streaming

std::string JsonEscape(const std::string &s) {
  std::string out;
  out.reserve(s.size() + 8);
  for (unsigned char c : s) {
    switch (c) {
      case '"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      case '\b':
        out += "\\b";
        break;
      case '\f':
        out += "\\f";
        break;
      case '\n':
        out += "\\n";
        break;
      case '\r':
        out += "\\r";
        break;
      case '\t':
        out += "\\t";
        break;
      default:
        if (c < 0x20) {
          char buf[8];
          std::snprintf(buf, sizeof(buf), "\\u%04x", c);
          out += buf;
        } else {
          out.push_back(static_cast<char>(c));
        }
        break;
    }
  }
  return out;
}

std::string FormatJsonLine(const std::string &text, bool is_final, int segment) {
  return "{\"segment\":" + std::to_string(segment) +
         ",\"final\":" + (is_final ? "true" : "false") + ",\"text\":\"" +
         JsonEscape(text) + "\"}\n";
}

bool SendAll(int fd, const char *data, size_t len) {
  size_t sent = 0;
  while (sent < len) {
    ssize_t n = ::send(fd, data + sent, len - sent, MSG_NOSIGNAL);
    if (n < 0) {
      if (errno == EINTR) {
        continue;
      }
      return false;
    }
    if (n == 0) {
      return false;
    }
    sent += static_cast<size_t>(n);
  }
  return true;
}

bool SendJson(int fd, const std::string &text, bool is_final, int segment) {
  std::string line = FormatJsonLine(text, is_final, segment);
  return SendAll(fd, line.data(), line.size());
}

void EmitJsonStdout(const std::string &text, bool is_final, int segment) {
  std::string line = FormatJsonLine(text, is_final, segment);
  std::fwrite(line.data(), 1, line.size(), stdout);
  std::fflush(stdout);
}

int CreateUnixListener(const std::string &socket_path, struct stat *out_stat) {
  struct sockaddr_un addr;
  std::memset(&addr, 0, sizeof(addr));
  if (socket_path.size() >= sizeof(addr.sun_path)) {
    std::fprintf(stderr, "ERROR: Socket path too long: %s\n", socket_path.c_str());
    return -1;
  }

  ::unlink(socket_path.c_str());

  int fd = ::socket(AF_UNIX, SOCK_STREAM, 0);
  if (fd < 0) {
    std::fprintf(stderr, "ERROR: socket() failed: %s\n", std::strerror(errno));
    return -1;
  }

  addr.sun_family = AF_UNIX;
  std::strncpy(addr.sun_path, socket_path.c_str(), sizeof(addr.sun_path) - 1);

  if (::bind(fd, reinterpret_cast<struct sockaddr *>(&addr), sizeof(addr)) < 0) {
    std::fprintf(stderr, "ERROR: bind(%s) failed: %s\n", socket_path.c_str(),
                 std::strerror(errno));
    ::close(fd);
    return -1;
  }

  ::chmod(socket_path.c_str(), 0600);
  if (::stat(socket_path.c_str(), out_stat) != 0) {
    std::memset(out_stat, 0, sizeof(*out_stat));
  }

  if (::listen(fd, 4) < 0) {
    std::fprintf(stderr, "ERROR: listen(%s) failed: %s\n", socket_path.c_str(),
                 std::strerror(errno));
    ::close(fd);
    ::unlink(socket_path.c_str());
    return -1;
  }

  return fd;
}

void UnlinkIfOwned(const std::string &socket_path, const struct stat &bound_stat) {
  if (socket_path.empty() || bound_stat.st_ino == 0) {
    return;
  }
  struct stat cur;
  if (::stat(socket_path.c_str(), &cur) == 0 && cur.st_dev == bound_stat.st_dev &&
      cur.st_ino == bound_stat.st_ino) {
    ::unlink(socket_path.c_str());
  }
}

void HandleClient(sherpa_onnx::OnlineRecognizer &recognizer, int client_fd) {
  auto stream = recognizer.CreateStream();
  if (!stream) {
    const char *err = "{\"error\":\"failed to create QNN stream\"}\n";
    SendAll(client_fd, err, std::strlen(err));
    return;
  }

  const char *ready_msg = "{\"ready\":true}\n";
  if (!SendAll(client_fd, ready_msg, std::strlen(ready_msg))) {
    return;
  }

  constexpr size_t kRawBufBytes = kChunkSamples * sizeof(int16_t);
  std::vector<uint8_t> raw_buf(kRawBufBytes + 1);
  std::vector<float> samples;
  samples.reserve(kChunkSamples + 1);

  bool has_carry = false;
  uint8_t carry_byte = 0;
  std::string last_text;
  int segment = 0;
  bool send_ok = true;

  while (!g_stop && send_ok) {
    size_t offset = 0;
    if (has_carry) {
      raw_buf[0] = carry_byte;
      offset = 1;
      has_carry = false;
    }

    ssize_t n = ::read(client_fd, raw_buf.data() + offset, kRawBufBytes);
    if (n < 0) {
      if (errno == EINTR) {
        if (offset == 1) {
          carry_byte = raw_buf[0];
          has_carry = true;
        }
        continue;
      }
      break;
    }
    if (n == 0) {
      break;  // Client finished sending audio (EOF / SHUT_WR)
    }

    size_t total_bytes = offset + static_cast<size_t>(n);
    if ((total_bytes & 1U) != 0) {
      carry_byte = raw_buf[total_bytes - 1];
      has_carry = true;
      total_bytes -= 1;
    }
    if (total_bytes == 0) {
      continue;
    }

    size_t num_samples = total_bytes / sizeof(int16_t);
    samples.resize(num_samples);
    for (size_t i = 0; i < num_samples; ++i) {
      int16_t s = 0;
      std::memcpy(&s, raw_buf.data() + i * sizeof(int16_t), sizeof(int16_t));
      samples[i] = static_cast<float>(s) / 32768.0f;
    }

    stream->AcceptWaveform(kSampleRate, samples.data(), static_cast<int32_t>(num_samples));
    while (recognizer.IsReady(stream.get())) {
      recognizer.DecodeStream(stream.get());
    }

    std::string text = recognizer.GetResult(stream.get()).text;
    bool is_endpoint = recognizer.IsEndpoint(stream.get());

    if (text != last_text) {
      send_ok = SendJson(client_fd, text, is_endpoint, segment);
      last_text = text;
    } else if (is_endpoint && !text.empty()) {
      send_ok = SendJson(client_fd, text, true, segment);
    }

    if (is_endpoint) {
      if (!text.empty()) {
        ++segment;
      }
      recognizer.Reset(stream.get());
      last_text.clear();
    }
  }

  if (!send_ok || g_stop) {
    return;
  }

  // Flush tail padding so the final words are decoded cleanly.
  std::vector<float> tail(static_cast<size_t>(kSampleRate * 0.8f), 0.0f);
  stream->AcceptWaveform(kSampleRate, tail.data(), static_cast<int32_t>(tail.size()));
  stream->InputFinished();
  while (recognizer.IsReady(stream.get())) {
    recognizer.DecodeStream(stream.get());
  }

  std::string final_text = recognizer.GetResult(stream.get()).text;
  if (!final_text.empty() || !last_text.empty()) {
    SendJson(client_fd, final_text, true, segment);
  }
}

int RunStdinMode(sherpa_onnx::OnlineRecognizer &recognizer) {
  auto stream = recognizer.CreateStream();
  if (!stream) {
    std::fprintf(stderr, "ERROR: Failed to create QNN online stream\n");
    return 3;
  }

  // Signal caller that NPU context is loaded and ready for PCM audio.
  std::fprintf(stdout, "READY\n");
  std::fflush(stdout);

  std::vector<int16_t> pcm_buf(kChunkSamples);
  std::vector<float> samples(kChunkSamples);

  std::string last_text;
  int segment = 0;

  while (!g_stop) {
    size_t n = std::fread(pcm_buf.data(), sizeof(int16_t), kChunkSamples, stdin);
    if (n == 0) {
      break;
    }

    samples.resize(n);
    for (size_t i = 0; i < n; ++i) {
      samples[i] = static_cast<float>(pcm_buf[i]) / 32768.0f;
    }

    stream->AcceptWaveform(kSampleRate, samples.data(), static_cast<int32_t>(n));
    while (recognizer.IsReady(stream.get())) {
      recognizer.DecodeStream(stream.get());
    }

    std::string text = recognizer.GetResult(stream.get()).text;
    bool is_endpoint = recognizer.IsEndpoint(stream.get());

    if (text != last_text) {
      EmitJsonStdout(text, is_endpoint, segment);
      last_text = text;
    } else if (is_endpoint && !text.empty()) {
      EmitJsonStdout(text, true, segment);
    }

    if (is_endpoint) {
      if (!text.empty()) {
        ++segment;
      }
      recognizer.Reset(stream.get());
      last_text.clear();
    }
  }

  // Flush tail padding so the final words are decoded cleanly.
  std::vector<float> tail(static_cast<size_t>(kSampleRate * 0.8f), 0.0f);
  stream->AcceptWaveform(kSampleRate, tail.data(), static_cast<int32_t>(tail.size()));
  stream->InputFinished();
  while (recognizer.IsReady(stream.get())) {
    recognizer.DecodeStream(stream.get());
  }

  std::string final_text = recognizer.GetResult(stream.get()).text;
  if (!final_text.empty() || !last_text.empty()) {
    EmitJsonStdout(final_text, true, segment);
  }

  return 0;
}

int RunSocketServer(sherpa_onnx::OnlineRecognizer &recognizer,
                    const std::string &socket_path,
                    int32_t idle_timeout_sec) {
  struct stat bound_stat;
  std::memset(&bound_stat, 0, sizeof(bound_stat));

  int listen_fd = CreateUnixListener(socket_path, &bound_stat);
  if (listen_fd < 0) {
    return 4;
  }

  // Signal caller that NPU context is loaded and Unix socket is ready.
  std::fprintf(stdout, "READY\n");
  std::fflush(stdout);

  auto last_activity = std::chrono::steady_clock::now();

  while (!g_stop) {
    struct pollfd pfd;
    pfd.fd = listen_fd;
    pfd.events = POLLIN;
    pfd.revents = 0;

    int rc = ::poll(&pfd, 1, 500);
    if (rc < 0) {
      if (errno == EINTR) {
        continue;
      }
      std::fprintf(stderr, "ERROR: poll() failed: %s\n", std::strerror(errno));
      break;
    }

    if (rc == 0) {
      if (idle_timeout_sec > 0) {
        auto idle_sec = std::chrono::duration_cast<std::chrono::seconds>(
                            std::chrono::steady_clock::now() - last_activity)
                            .count();
        if (idle_sec >= idle_timeout_sec) {
          std::fprintf(stderr, "INFO: idle timeout (%ds) reached, unloading NPU context\n",
                       idle_timeout_sec);
          break;
        }
      }
      continue;
    }

    if ((pfd.revents & POLLIN) != 0) {
      int client_fd = ::accept(listen_fd, nullptr, nullptr);
      if (client_fd < 0) {
        if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK) {
          continue;
        }
        std::fprintf(stderr, "ERROR: accept() failed: %s\n", std::strerror(errno));
        continue;
      }
      HandleClient(recognizer, client_fd);
      ::close(client_fd);
      last_activity = std::chrono::steady_clock::now();
    }
  }

  ::close(listen_fd);
  UnlinkIfOwned(socket_path, bound_stat);
  return 0;
}

}  // namespace

int main(int argc, char *argv[]) {
  const char *usage =
      "lapis-npu-stream: Live streaming STT strictly on Qualcomm QNN HTP v75 NPU.\n"
      "Reads raw 16kHz mono s16le PCM from stdin (or Unix socket with --socket)\n"
      "and writes JSON lines to stdout (or the client socket).\n";

  ::signal(SIGPIPE, SIG_IGN);
  ::signal(SIGINT, HandleStopSignal);
  ::signal(SIGTERM, HandleStopSignal);

  sherpa_onnx::ParseOptions po(usage);
  sherpa_onnx::OnlineRecognizerConfig config;
  config.Register(&po);

  std::string socket_path;
  int32_t idle_timeout_sec = 300;
  po.Register("socket", &socket_path,
              "Optional Unix domain socket path for persistent warm NPU daemon mode");
  po.Register("idle-timeout", &idle_timeout_sec,
              "Idle seconds before unloading NPU context in --socket mode (0 = never)");

  po.Read(argc, argv);

  // Enforce strict NPU-only execution (never fall back to CPU).
  if (config.model_config.provider_config.provider != "qnn") {
    std::fprintf(stderr,
                 "ERROR: provider must be 'qnn' (strict NPU-only mode). Got '%s'\n",
                 config.model_config.provider_config.provider.c_str());
    return 2;
  }

  if (!config.Validate()) {
    std::fprintf(stderr, "ERROR: Invalid OnlineRecognizerConfig\n");
    return 2;
  }

  sherpa_onnx::OnlineRecognizer recognizer(config);

  if (!socket_path.empty()) {
    return RunSocketServer(recognizer, socket_path, idle_timeout_sec);
  }
  return RunStdinMode(recognizer);
}
