#import "HTTPServer.h"
#import "FlashManager.h"
#import "LCConfigManager.h"
#import "LCPreferences.h"
#import "LCRoutes.h"
#import "LCStatusManager.h"
#import "LCLog.h"
#import <sys/socket.h>
#import <sys/time.h>
#import <netinet/in.h>
#import <netinet/tcp.h>
#import <poll.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>

@implementation HTTPServer {
    int server_fd;
    int activeStreamClient;
    NSLock *streamLock;
    dispatch_queue_t flashQueue;
    dispatch_semaphore_t requestSlots;
    NSString *accessToken;
}

- (instancetype)init {
    self = [super init];

    if (self) {
        activeStreamClient = -1;
        streamLock = [[NSLock alloc] init];
        requestSlots = dispatch_semaphore_create(4);
        flashQueue = dispatch_queue_create("com.fabiswdevbeg.legacycam.flash", DISPATCH_QUEUE_SERIAL);
    }

    return self;
}

- (void)start {
    [self reloadAccessToken];

    if (!self.statusManager) {
        self.statusManager = [[LCStatusManager alloc] init];
    }

    dispatch_async(flashQueue, ^{
        [FlashManager refreshTorchAvailability];
        LCLog(@"initial torch availability: %@", [FlashManager isTorchAvailable] ? @"available" : @"unavailable");
    });
    
    server_fd = socket(AF_INET, SOCK_STREAM, 0);
    if (server_fd < 0) {
        LCLog(@"HTTP socket creation failed: %s", strerror(errno));
        return;
    }

    int opt = 1;
    setsockopt(server_fd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));

    struct sockaddr_in addr = {0};
    addr.sin_family = AF_INET;
    addr.sin_port = htons([LCConfigManager sharedManager].port);
    addr.sin_addr.s_addr = INADDR_ANY;

    if (bind(server_fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        LCLog(@"HTTP bind on port %u failed: %s", ntohs(addr.sin_port), strerror(errno));
        close(server_fd);
        server_fd = -1;
        return;
    }

    if (listen(server_fd, 16) < 0) {
        LCLog(@"HTTP listen failed: %s", strerror(errno));
        close(server_fd);
        server_fd = -1;
        return;
    }

    LCLog(@"HTTP server listening on port %u", ntohs(addr.sin_port));

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self loop];
    });
}

- (void)loop {

    while (1) {

        int client = accept(server_fd, NULL, NULL);
        if (client < 0) continue;

        if (dispatch_semaphore_wait(requestSlots, DISPATCH_TIME_NOW) != 0) {
            close(client);
            continue;
        }

        [self configureClientSocket:client forStream:NO];

        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self handleRequest:client];
            dispatch_semaphore_signal(requestSlots);
        });
    }
}

- (void)handleRequest:(int)client {
    @autoreleasepool {
        NSString *request = [self readRequest:client];
        if (!request) {
            close(client);
            return;
        }

        NSArray *lines = [request componentsSeparatedByString:@"\r\n"];
        NSArray *requestLine = [lines[0] componentsSeparatedByString:@" "];
        if (requestLine.count != 3 || ![requestLine[0] isEqualToString:@"GET"]) {
            [self sendError:@"400 Bad Request" client:client];
            return;
        }

        NSMutableDictionary *headers = [[NSMutableDictionary alloc] init];
        for (NSUInteger i = 1; i < lines.count; i++) {
            NSString *line = lines[i];
            NSRange colon = [line rangeOfString:@":"];
            if (colon.location != NSNotFound) {
                NSString *name = [[line substringToIndex:colon.location] lowercaseString];
                headers[name] = [[line substringFromIndex:colon.location + 1]
                    stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            }
        }

        [streamLock lock];
        NSString *token = accessToken;
        [streamLock unlock];
        if (![self authorize:headers[@"authorization"] token:token]) {
            [self sendError:@"401 Unauthorized" client:client];
            return;
        }

        NSString *path = requestLine[1];
        if ([path isEqualToString:LCRoutePing]) {
            [self sendJSON:@{@"ok": @YES} client:client];
            return;
        }

        if ([path isEqualToString:LCRouteStatus]) {
            [self sendJSON:[self statusPayload] client:client];
            return;
        }

        if ([path isEqualToString:LCRouteFlashStatus]) {
            [self sendJSON:@{
                @"enabled": @([FlashManager isFlashEnabled]),
                @"available": @([FlashManager isTorchAvailable]),
                @"error": [FlashManager lastError] ?: @""
            } client:client];
            return;
        }

        if ([path isEqualToString:LCRouteFlashOn]) {
            dispatch_async(flashQueue, ^{
                [FlashManager setFlash:YES];
            });
            [self sendFlashAccepted:YES client:client];
            return;
        }

        if ([path isEqualToString:LCRouteFlashOff]) {
            dispatch_async(flashQueue, ^{
                [FlashManager setFlash:NO];
            });
            [self sendFlashAccepted:NO client:client];
            return;
        }

        if ([path isEqualToString:LCRouteStream]) {
            BOOL control = [[headers[@"upgrade"] lowercaseString] isEqualToString:@"legacycam/1"];
            if (!control && (![LCPreferences isCameraEnabled] ||
                             !self.camera.isRunning || !self.camera.producingFrames)) {
                [self sendUnavailable:client];
                return;
            }

            [self sendMJPEG:client control:control token:token];
            return;
        }

        [self sendDiagnostics:client];
    }
}

- (NSDictionary *)statusPayload {
    NSMutableDictionary *payload = [[self.statusManager statusDictionaryWithFlashEnabled:[FlashManager isFlashEnabled]
                                                                           cameraEnabled:[LCPreferences isCameraEnabled]
                                                                           cameraRunning:self.camera.isRunning
                                                                             cameraError:self.camera.lastError] mutableCopy];

    payload[@"flash_available"] = @([FlashManager isTorchAvailable]);
    payload[@"flash_error"] = [FlashManager lastError] ?: @"";
    payload[@"frame_sequence"] = @(self.camera.latestJPEGSequence);
    payload[@"latest_jpeg_bytes"] = @(self.camera.latestJPEG.length);
    payload[@"camera_producing_frames"] = @(self.camera.producingFrames);
    payload[@"max_stream_clients"] = @([LCConfigManager sharedManager].maxStreamClients);

    return payload;
}

- (void)reloadAccessToken {
    NSString *token = [LCPreferences accessToken];
    [streamLock lock];
    if (accessToken != token && ![accessToken isEqualToString:token]) {
        accessToken = token;
        if (activeStreamClient >= 0) {
            shutdown(activeStreamClient, SHUT_RDWR);
        }
    }
    [streamLock unlock];
}

- (NSString *)readRequest:(int)client {
    char buffer[4097];
    size_t size = 0;
    NSTimeInterval deadline = [NSProcessInfo processInfo].systemUptime + 3;
    while (size < sizeof(buffer) - 1 && [NSProcessInfo processInfo].systemUptime < deadline) {
        ssize_t count = recv(client, buffer + size, sizeof(buffer) - 1 - size, 0);
        if (count <= 0) {
            return nil;
        }
        size += count;
        buffer[size] = '\0';
        if (strstr(buffer, "\r\n\r\n")) {
            return [[NSString alloc] initWithBytes:buffer length:size encoding:NSUTF8StringEncoding];
        }
    }
    return nil;
}

- (BOOL)authorize:(NSString *)authorization token:(NSString *)token {
    if (!token || ![authorization hasPrefix:@"Bearer "]) {
        return NO;
    }

    NSData *expected = [token dataUsingEncoding:NSASCIIStringEncoding];
    NSData *received = [[authorization substringFromIndex:7] dataUsingEncoding:NSASCIIStringEncoding];
    if (received.length != expected.length) {
        return NO;
    }

    const uint8_t *a = expected.bytes;
    const uint8_t *b = received.bytes;
    volatile uint8_t difference = 0;
    for (NSUInteger i = 0; i < expected.length; i++) {
        difference |= a[i] ^ b[i];
    }
    return difference == 0;
}

- (void)sendError:(NSString *)status client:(int)client {
    [self writeString:[NSString stringWithFormat:
        @"HTTP/1.1 %@\r\nConnection: close\r\nContent-Length: 0\r\n\r\n", status]
               client:client];
    close(client);
}

- (void)sendMJPEG:(int)client control:(BOOL)control token:(NSString *)token {
    [self configureClientSocket:client forStream:YES];

    [streamLock lock];
    BOOL authorized = [token isEqualToString:accessToken];
    BOOL occupied = activeStreamClient >= 0;
    if (authorized && !occupied) {
        activeStreamClient = client;
        [self.camera setStreaming:YES];
        [self.statusManager incrementStreamClients];
    }
    [streamLock unlock];

    if (!authorized || occupied) {
        [self sendError:authorized ? @"409 Conflict" : @"401 Unauthorized" client:client];
        return;
    }

    LCLog(@"MJPEG stream connected");
    NSString *header = control
        ? @"HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: legacycam/1\r\n\r\n"
        : @"HTTP/1.1 200 OK\r\nConnection: close\r\n"
           "Content-Type: multipart/x-mixed-replace; boundary=frame\r\n\r\n";

    if ([self writeString:header client:client]) {
        [self streamFrames:client control:control];
    }
    [self finishStreamClient:client];
    LCLog(@"MJPEG stream disconnected");
}

- (void)streamFrames:(int)client control:(BOOL)control {
    NSUInteger lastSequence = 0;
    NSTimeInterval nextStatus = 0;
    char command[8];
    size_t commandLength = 0;
    int waitMs = (int)([LCConfigManager sharedManager].frameIntervalUsec / 2000);
    struct pollfd socketPoll = {client, POLLIN, 0};

    while (1) {
        @autoreleasepool {
            NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
            if (control && now >= nextStatus) {
                if (![self writeStatusPart:client flashResult:NO]) {
                    return;
                }
                nextStatus = now + 5;
            }

            NSUInteger sequence = 0;
            NSData *jpg = [self.camera latestJPEGWithSequence:&sequence];
            if (jpg && sequence != lastSequence) {
                if (![self writePart:jpg type:@"image/jpeg" client:client]) {
                    return;
                }
                lastSequence = sequence;
            }

            int ready = poll(&socketPoll, 1, waitMs);
            if (ready < 0 && errno == EINTR) {
                continue;
            }
            if (ready < 0 || (socketPoll.revents & (POLLERR | POLLHUP | POLLNVAL))) {
                return;
            }
            if (!(socketPoll.revents & POLLIN)) {
                continue;
            }

            ssize_t count = recv(client, command + commandLength, sizeof(command) - commandLength, 0);
            if (count <= 0 || !control) {
                return;
            }
            commandLength += count;
            if (commandLength == sizeof(command)) {
                BOOL enable = memcmp(command, "flash 1\n", sizeof(command)) == 0;
                if (!enable && memcmp(command, "flash 0\n", sizeof(command)) != 0) {
                    return;
                }
                dispatch_sync(flashQueue, ^{
                    [FlashManager setFlash:enable];
                });
                if (![self writeStatusPart:client flashResult:YES]) {
                    return;
                }
                commandLength = 0;
                nextStatus = [NSProcessInfo processInfo].systemUptime + 5;
            }
        }
    }
}

- (BOOL)writeStatusPart:(int)client flashResult:(BOOL)flashResult {
    NSMutableDictionary *status = [[self statusPayload] mutableCopy];
    if (flashResult) {
        status[@"flash_result"] = @YES;
    }
    NSData *body = [NSJSONSerialization dataWithJSONObject:status options:0 error:NULL];
    return body && [self writePart:body type:@"application/json" client:client];
}

- (BOOL)writePart:(NSData *)body type:(NSString *)type client:(int)client {
    NSString *meta = [NSString stringWithFormat:
        @"--frame\r\nContent-Type: %@\r\nContent-Length: %lu\r\n\r\n",
        type, (unsigned long)body.length];
    return [self writeString:meta client:client] &&
           [self writeData:body client:client] &&
           [self writeBytes:"\r\n" length:2 client:client];
}

- (void)finishStreamClient:(int)client {
    [streamLock lock];

    if (activeStreamClient == client) {
        activeStreamClient = -1;
        [self.camera setStreaming:NO];
        [self.statusManager decrementStreamClients];
    }

    close(client);
    [streamLock unlock];
}

- (void)configureClientSocket:(int)client forStream:(BOOL)stream {
    int noDelay = 1;
    int keepAlive = 1;
    setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noDelay, sizeof(noDelay));
    setsockopt(client, IPPROTO_TCP, TCP_NODELAY, &noDelay, sizeof(noDelay));
    setsockopt(client, SOL_SOCKET, SO_KEEPALIVE, &keepAlive, sizeof(keepAlive));

    struct timeval receiveTimeout;
    receiveTimeout.tv_sec = stream ? 5 : 2;
    receiveTimeout.tv_usec = 0;
    setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &receiveTimeout, sizeof(receiveTimeout));

    struct timeval sendTimeout;
    sendTimeout.tv_sec = stream ? 5 : 2;
    sendTimeout.tv_usec = 0;
    setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &sendTimeout, sizeof(sendTimeout));
}

- (BOOL)writeString:(NSString *)string client:(int)client {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    return [self writeData:data client:client];
}

- (BOOL)writeData:(NSData *)data client:(int)client {
    return [self writeBytes:data.bytes length:data.length client:client];
}

- (BOOL)writeBytes:(const void *)bytes length:(NSUInteger)length client:(int)client {
    const uint8_t *cursor = bytes;
    NSUInteger remaining = length;

    while (remaining > 0) {
        ssize_t written = write(client, cursor, remaining);

        if (written < 0 && errno == EINTR) {
            continue;
        }
        if (written <= 0) {
            return NO;
        }

        cursor += written;
        remaining -= written;
    }

    return YES;
}

- (void)sendJSON:(NSDictionary *)payload client:(int)client {
    NSError *error = nil;
    NSData *body = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&error];

    if (!body || error) {
        body = [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
    }

    NSString *header = [NSString stringWithFormat:
        @"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %lu\r\n\r\n",
        (unsigned long)body.length];

    [self writeString:header client:client];
    [self writeData:body client:client];
    close(client);
}

- (void)sendFlashAccepted:(BOOL)enabled client:(int)client {
    NSDictionary *payload = @{
        @"accepted": @YES,
        @"requested_enabled": @(enabled),
        @"enabled": @([FlashManager isFlashEnabled]),
        @"available": @([FlashManager isTorchAvailable]),
        @"error": [FlashManager lastError] ?: @""
    };
    NSData *body = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
    NSString *header = [NSString stringWithFormat:
        @"HTTP/1.1 202 Accepted\r\nContent-Type: application/json\r\nContent-Length: %lu\r\n\r\n",
        (unsigned long)body.length];

    [self writeString:header client:client];
    [self writeData:body client:client];
    close(client);
}

- (void)sendUnavailable:(int)client {
    NSDictionary *payload = [self statusPayload];
    NSError *error = nil;
    NSData *body = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&error];

    if (!body || error) {
        body = [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
    }

    NSString *header = [NSString stringWithFormat:
        @"HTTP/1.1 503 Service Unavailable\r\nContent-Type: application/json\r\nContent-Length: %lu\r\n\r\n",
        (unsigned long)body.length];

    [self writeString:header client:client];
    [self writeData:body client:client];
    close(client);
}

- (void)sendDiagnostics:(int)client {
    NSDictionary *status = [self statusPayload];
    NSString *body = [NSString stringWithFormat:
        @"<!doctype html><html><head><title>LegacyCam</title></head>"
        "<body><h1>LegacyCam</h1><pre>%@</pre>"
        "<p><a href=\"/stream\">stream</a> <a href=\"/status\">status</a></p></body></html>",
        status];

    NSData *data = [body dataUsingEncoding:NSUTF8StringEncoding];
    NSString *header = [NSString stringWithFormat:
        @"HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: %lu\r\n\r\n",
        (unsigned long)data.length];

    [self writeString:header client:client];
    [self writeData:data client:client];
    close(client);
}

@end
