use std::io::{BufRead, BufReader, ErrorKind, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

pub struct RecordedRequest {
    pub head: String,
    pub body: String,
}

pub const REQUEST_DEADLINE: Duration = Duration::from_secs(20);

pub fn accept_within(listener: &TcpListener, deadline: Duration) -> TcpStream {
    listener.set_nonblocking(true).unwrap();
    let started = Instant::now();
    loop {
        match listener.accept() {
            Ok((stream, _)) => {
                stream.set_nonblocking(false).unwrap();
                stream.set_read_timeout(Some(deadline)).unwrap();
                return stream;
            }
            Err(e) if e.kind() != ErrorKind::WouldBlock => panic!("accept: {e}"),
            Err(_) if started.elapsed() > deadline => {
                panic!("proofd sent no request within {deadline:?}")
            }
            Err(_) => std::thread::sleep(Duration::from_millis(5)),
        }
    }
}

pub fn serve_one_request(status: &str, body: &str) -> (String, JoinHandle<RecordedRequest>) {
    let (base_url, server) = serve_requests([(status, body)]);
    let only_request = std::thread::spawn(move || {
        let [request] = server.join().unwrap();
        request
    });
    (base_url, only_request)
}

pub fn serve_requests<const N: usize>(
    replies: [(&str, &str); N],
) -> (String, JoinHandle<[RecordedRequest; N]>) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let base_url = format!("http://{}/v1", listener.local_addr().unwrap());
    let responses = replies.map(|(status, body)| {
        format!(
            "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
        )
    });
    let handle = std::thread::spawn(move || {
        responses.map(|response| {
            let mut stream = accept_within(&listener, REQUEST_DEADLINE);
            let mut reader = BufReader::new(stream.try_clone().unwrap());
            let mut head = String::new();
            loop {
                let mut line = String::new();
                reader.read_line(&mut line).unwrap();
                if line.trim().is_empty() {
                    break;
                }
                head.push_str(&line);
            }
            let content_length = head
                .lines()
                .find_map(|line| {
                    let (name, value) = line.split_once(':')?;
                    name.eq_ignore_ascii_case("content-length")
                        .then(|| value.trim().parse::<usize>().unwrap())
                })
                .unwrap_or(0);
            let mut body = vec![0; content_length];
            reader.read_exact(&mut body).unwrap();
            stream.write_all(response.as_bytes()).unwrap();
            RecordedRequest {
                head,
                body: String::from_utf8(body).unwrap(),
            }
        })
    });
    (base_url, handle)
}
