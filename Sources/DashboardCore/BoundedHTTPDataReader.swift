import Foundation

enum BoundedHTTPReadError: Error {
    case invalidResponse
    case payloadTooLarge
}

/// Streams HTTP response bodies in OS-sized chunks via `URLSessionDataDelegate` instead of
/// suspending a Swift task on every byte (`URLSession.AsyncBytes`), enforcing `maximumBytes`
/// on both `expectedContentLength` and accumulated chunk bytes.
final class BoundedHTTPDataReader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let maximumBytes: Int
    private let forwardingDelegate: (any URLSessionTaskDelegate)?
    private let lock = NSLock()
    private var response: HTTPURLResponse?
    private var buffer = Data()
    private var continuation: CheckedContinuation<(Data, HTTPURLResponse), any Error>?
    private var result: Result<(Data, HTTPURLResponse), any Error>?

    private init(maximumBytes: Int, forwardingDelegate: (any URLSessionTaskDelegate)?) {
        self.maximumBytes = maximumBytes
        self.forwardingDelegate = forwardingDelegate
    }

    static func fetch(
        _ request: URLRequest,
        using session: URLSession,
        maximumBytes: Int
    ) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        let reader = BoundedHTTPDataReader(
            maximumBytes: maximumBytes,
            forwardingDelegate: session.delegate as? any URLSessionTaskDelegate
        )
        let delegateSession = URLSession(configuration: session.configuration, delegate: reader, delegateQueue: nil)
        let task = delegateSession.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                reader.attach(continuation, for: task, session: delegateSession)
            }
        } onCancel: {
            task.cancel()
            delegateSession.invalidateAndCancel()
            reader.finish(with: .failure(CancellationError()))
        }
    }

    private func attach(
        _ continuation: CheckedContinuation<(Data, HTTPURLResponse), any Error>,
        for task: URLSessionDataTask,
        session: URLSession
    ) {
        lock.lock()
        if let completed = result {
            lock.unlock()
            continuation.resume(with: completed)
            return
        }
        if Task.isCancelled {
            result = .failure(CancellationError())
            lock.unlock()
            task.cancel()
            session.invalidateAndCancel()
            continuation.resume(throwing: CancellationError())
            return
        }
        self.continuation = continuation
        lock.unlock()
        task.resume()
    }

    private func finish(with outcome: Result<(Data, HTTPURLResponse), any Error>) {
        lock.lock()
        guard result == nil else {
            lock.unlock()
            return
        }
        result = outcome
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(with: outcome)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        if let forwardingDelegate,
           forwardingDelegate.responds(to: #selector(URLSessionTaskDelegate.urlSession(_:task:willPerformHTTPRedirection:newRequest:completionHandler:))) {
            forwardingDelegate.urlSession?(session, task: task, willPerformHTTPRedirection: response, newRequest: request, completionHandler: completionHandler)
            return
        }
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if let forwardingDelegate,
           forwardingDelegate.responds(to: #selector(URLSessionTaskDelegate.urlSession(_:task:didReceive:completionHandler:))) {
            forwardingDelegate.urlSession?(session, task: task, didReceive: challenge, completionHandler: completionHandler)
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            session.invalidateAndCancel()
            finish(with: .failure(BoundedHTTPReadError.invalidResponse))
            return
        }
        if response.expectedContentLength > Int64(maximumBytes) {
            completionHandler(.cancel)
            session.invalidateAndCancel()
            finish(with: .failure(BoundedHTTPReadError.payloadTooLarge))
            return
        }
        lock.lock()
        self.response = http
        if response.expectedContentLength > 0 {
            self.buffer.reserveCapacity(Int(response.expectedContentLength))
        }
        lock.unlock()
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        guard result == nil else {
            lock.unlock()
            return
        }
        if buffer.count + data.count > maximumBytes {
            lock.unlock()
            dataTask.cancel()
            session.invalidateAndCancel()
            finish(with: .failure(BoundedHTTPReadError.payloadTooLarge))
            return
        }
        buffer.append(data)
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error {
            session.invalidateAndCancel()
            finish(with: .failure(error))
            return
        }
        lock.lock()
        let http = response
        let data = buffer
        lock.unlock()
        session.finishTasksAndInvalidate()
        guard let http else {
            finish(with: .failure(BoundedHTTPReadError.invalidResponse))
            return
        }
        finish(with: .success((data, http)))
    }
}
