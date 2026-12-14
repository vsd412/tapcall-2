#import "USB.h"
#import <arpa/inet.h>
#import <netinet/tcp.h>
#import <sys/socket.h>
#import <unistd.h>

// The web page can only select a fixed action. No user-supplied executable,
// arguments, device paths, serials or shell commands cross this bridge.
static NSString *findADB(void) {
    for (NSString *path in @[@"/opt/homebrew/bin/adb", @"/usr/local/bin/adb",
            [@"~/Library/Android/sdk/platform-tools/adb" stringByExpandingTildeInPath]]) {
        if ([NSFileManager.defaultManager isExecutableFileAtPath:path]) return path;
    }
    return nil;
}

static NSString *run(NSString *path, NSArray *args) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:path];
    task.arguments = [@[@"-d"] arrayByAddingObjectsFromArray:args];
    NSPipe *pipe = [NSPipe pipe];
    task.standardOutput = pipe;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    if (![task launchAndReturnError:nil]) return nil;
    for (int i=0; i<100 && task.running; i++) usleep(50000);
    if (task.running) { [task terminate]; return nil; }
    if (task.terminationStatus != 0) return nil;
    NSData *data = [pipe.fileHandleForReading readDataToEndOfFile];
    return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

@implementation USB {
    dispatch_queue_t _worker;
    dispatch_group_t _group;
    NSUInteger _generation;
    int _fd;
}

- (instancetype)init {
    if ((self = [super init])) {
        _worker = dispatch_queue_create("org.motionreplay.usb", DISPATCH_QUEUE_SERIAL);
        _group = dispatch_group_create();
        _fd = -1;
    }
    return self;
}

- (BOOL)valid:(NSUInteger)token {
    @synchronized (self) { return token == _generation; }
}

- (void)stop {
    @synchronized (self) {
        _generation++;
        if (_fd >= 0) shutdown(_fd, SHUT_RDWR);
    }
}

- (void)finish {
    [self stop];
    dispatch_group_wait(_group, dispatch_time(DISPATCH_TIME_NOW, 1200*NSEC_PER_MSEC));
}

- (void)command:(NSString *)command {
    if (command.length != 1 || ![@"LMHTtAa" containsString:command]) return;
    @synchronized (self) {
        if (_fd >= 0 && send(_fd, command.UTF8String, 1, MSG_DONTWAIT) != 1)
            shutdown(_fd, SHUT_RDWR);
    }
}

- (void)emit:(NSArray *)packets token:(NSUInteger)token {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([self valid:token] && self.receive) self.receive(packets);
    });
}

- (BOOL)stream:(int)fd token:(NSUInteger)token {
    char bytes[4096];
    NSMutableData *line = [NSMutableData data];
    BOOL connected = NO;
    while ([self valid:token]) {
        ssize_t n = recv(fd, bytes, sizeof(bytes), 0);
        if (n <= 0) break;
        @autoreleasepool {
            NSMutableArray *batch = [NSMutableArray array];
            for (ssize_t i=0; i<n; i++) {
                if (bytes[i] != '\n') {
                    if (line.length >= 2048) return YES;
                    [line appendBytes:bytes+i length:1];
                    continue;
                }
                id packet = [NSJSONSerialization JSONObjectWithData:line options:0 error:nil];
                line.length = 0;
                if (![packet isKindOfClass:NSArray.class]) return YES;
                if (!connected) {
                    if ([packet count] != 3 || ![packet[0] isEqual:@"motion-v2"] ||
                        ![packet[1] isKindOfClass:NSString.class] || ![packet[2] isEqual:@2]) return YES;
                    connected = YES;
                } else if ([packet count] != 7 || ![packet[0] isKindOfClass:NSNumber.class]) {
                    return YES;
                }
                [batch addObject:packet];
            }
            if (batch.count) [self emit:batch token:token];
        }
    }
    return connected;
}

- (NSString *)connect:(NSUInteger)token {
    NSString *adb = findADB();
    if (!adb) return @"noADB";
    if (![run(adb, @[@"get-state"]) isEqual:@"device"]) return @"noUSB";
    if (![self valid:token]) return nil;
    NSString *result = run(adb, @[@"shell", @"am", @"start", @"-a", @"org.motionstudy.live.CONNECT", @"-n",
                                  @"org.motionstudy.live/.LiveActivity"]);
    if (!result || [result containsString:@"Error"]) return @"noApp";
    if (![self valid:token]) return nil;
    NSString *port = run(adb, @[@"forward", @"tcp:0", @"localabstract:org.motionstudy.live.v2"]);
    if (port.integerValue < 1 || port.integerValue > 65535 ||
        ![port isEqual:@(port.integerValue).stringValue]) return @"noUSB";
    struct sockaddr_in address = {.sin_len = sizeof(address), .sin_family = AF_INET,
        .sin_port = htons((uint16_t)port.integerValue), .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    BOOL connected = NO;
    // The Android activity may still be starting when the first forward opens.
    for (int attempt=0; attempt<18 && !connected && [self valid:token]; attempt++) {
        int fd = socket(AF_INET, SOCK_STREAM, 0);
        if (fd < 0) break;
        int yes = 1;
        struct timeval timeout = {2,0};
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &yes, sizeof(yes));
        if (connect(fd, (struct sockaddr *)&address, sizeof(address)) == 0) {
            @synchronized (self) { if (token == _generation) _fd = fd; }
            connected = [self stream:fd token:token];
            @synchronized (self) { _fd = -1; }
        }
        close(fd);
        if (!connected) usleep(140000);
    }
    run(adb, @[@"forward", @"--remove", [@"tcp:" stringByAppendingString:port]]);
    return connected ? @"lostUSB" : @"noApp";
}

- (void)start {
    [self stop];
    NSUInteger token;
    @synchronized (self) { token = _generation; }
    dispatch_group_async(_group, _worker, ^{
        @autoreleasepool {
            if (![self valid:token]) return;
            NSString *error = [self connect:token];
            if (error) [self emit:@[@[error]] token:token];
        }
    });
}
@end
