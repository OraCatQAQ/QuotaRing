import CryptoKit
import Foundation
import Network
import Security

/// A second path to a paired private IP when the default route is taken by a VPN.
/// Only used by the three local bridge requests. Mesh destinations use the OS path.
final class WiFiRequest: @unchecked Sendable {
  private let queue = DispatchQueue(label: "com.orzcat.quotaring.wifi")
  private let network: NWConnection
  private var pending: CheckedContinuation<(Data, Int), Error>?
  private var buffer = Data()
  private var cancelled = false

  init(_ link: Connection, port: UInt16) {
    let options = NWProtocolTLS.Options()
    let pin = link.pin
    sec_protocol_options_set_verify_block(options.securityProtocolOptions, { _, trust, complete in
      let ref = sec_trust_copy_ref(trust).takeRetainedValue()
      guard let chain = SecTrustCopyCertificateChain(ref) as? [SecCertificate],
        let peer = chain.first else { complete(false); return }
      let digest = SHA256.hash(data: SecCertificateCopyData(peer) as Data)
        .map { String(format: "%02x", $0) }.joined()
      complete(digest == pin)
    }, queue)
    let params = NWParameters(tls: options, tcp: NWProtocolTCP.Options())
    params.requiredInterfaceType = .wifi
    network = NWConnection(host: NWEndpoint.Host(link.host), port: NWEndpoint.Port(rawValue: port)!, using: params)
  }
  func send(_ request: URLRequest, wait: Bool) async throws -> (Data,Int) {
    guard let url=request.url, let host=url.host, let port=url.port,
      let auth=request.value(forHTTPHeaderField:"Authorization") else { throw LinkError.invalid }
    var lines = ["\(request.httpMethod ?? "GET") \(url.path) HTTP/1.1", "Host: \(host):\(port)",
                 "Authorization: \(auth)", "Connection: close", "Content-Length: 0"]
    for key in ["X-QuotaRing-Cursor","X-QuotaRing-Wait"] {
      if let value=request.value(forHTTPHeaderField:key) {lines.append("\(key): \(value)")}
    }
    let bytes = Data((lines.joined(separator:"\r\n")+"\r\n\r\n").utf8)
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        queue.async {
          self.pending = continuation
          if self.cancelled {self.finish(.failure(CancellationError()));return}
          self.network.stateUpdateHandler = { [weak self] state in
            guard let self else {return}
            switch state {
            case .ready:
              self.network.send(content:bytes,completion:.contentProcessed { error in
                if let error {self.finish(.failure(error))} else {self.receive()}
              })
            case .failed(let error): self.finish(.failure(error))
            case .waiting: self.finish(.failure(LinkError.offline))
            default: break
            }
          }
          self.network.start(queue:self.queue)
          self.queue.asyncAfter(deadline:.now() + (wait ? 39 : 6)) { [weak self] in self?.finish(.failure(LinkError.offline)) }
        }
      }
    } onCancel: {
      self.queue.async {
        self.cancelled = true
        self.finish(.failure(CancellationError()))
      }
    }
  }
  private func receive() {
    network.receive(minimumIncompleteLength:1, maximumLength:8192) { data,_,ended,error in
      if let data {self.buffer.append(data)}
      guard self.buffer.count<68096 else {self.finish(.failure(LinkError.invalid));return}
      if let range = self.buffer.range(of:Data("\r\n\r\n".utf8)),
        let head = String(data:self.buffer[..<range.lowerBound],encoding:.utf8) {
        let lines=head.components(separatedBy:"\r\n")
        let words=lines[0].split(separator:" ")
        guard words.count>=2, let status=Int(words[1]) else {self.finish(.failure(LinkError.invalid));return}
        if status != 200 { self.finish(.success((Data(),status)));return }
        let body=self.buffer[range.upperBound...]
        if let length=lines.first(where:{$0.lowercased().hasPrefix("content-length:")}),
          let n=Int(length.dropFirst(15).trimmingCharacters(in:.whitespaces)), body.count==n {
          self.finish(.success((Data(body),status)));return
        }
      }
      if ended || error != nil {self.finish(.failure(LinkError.offline))}
      else if self.pending != nil {self.receive()}
    }
  }
  private func finish(_ result:Result<(Data,Int),Error>) {
    let done = pending
    pending=nil
    network.stateUpdateHandler=nil
    network.cancel()
    done?.resume(with:result)
  }
}
