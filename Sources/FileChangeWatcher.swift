import Foundation
import CoreServices

// FSEvents sleeps until the filesystem changes; bursts are merged into one update.
final class FileChangeWatcher: @unchecked Sendable {
    private final class CallbackBox {
        let receive: ([String],Bool)->Void
        init(_ receive:@escaping ([String],Bool)->Void) { self.receive=receive }
    }
    private let queue=DispatchQueue(label:"maomao.file-events",qos:.utility)
    private let accept:(String)->Bool
    private let onChange:()->Void
    private let delay:TimeInterval
    private var pending:DispatchWorkItem?
    private var stream:FSEventStreamRef?
    init(paths:[String],delay:TimeInterval=0.8,accept:@escaping (String)->Bool,onChange:@escaping ()->Void) {
        self.accept=accept;self.onChange=onChange;self.delay=delay
        let box=CallbackBox { [weak self] paths,rescan in self?.receive(paths,rescan:rescan) }
        var context=FSEventStreamContext(version:0,info:Unmanaged.passUnretained(box).toOpaque(),retain:{ pointer in
            guard let pointer else { return nil }
            return UnsafeRawPointer(Unmanaged<CallbackBox>.fromOpaque(pointer).retain().toOpaque())
        },release:{ pointer in
            if let pointer { Unmanaged<CallbackBox>.fromOpaque(pointer).release() }
        },copyDescription:nil)
        stream=FSEventStreamCreate(nil,{ _,info,count,raw,flags,_ in
            guard let info else { return }
            let box=Unmanaged<CallbackBox>.fromOpaque(info).takeUnretainedValue()
            let paths=unsafeBitCast(raw,to:NSArray.self) as? [String] ?? []
            let mask=FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped)
            let rescan=(0..<count).contains{flags[$0] & mask != 0}
            box.receive(paths,rescan)
        },&context,paths as CFArray,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.8,FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot))
        if let stream { FSEventStreamSetDispatchQueue(stream,queue);if !FSEventStreamStart(stream) { stop() } }
    }
    var started: Bool { stream != nil }
    private func receive(_ paths:[String],rescan:Bool) {
        guard rescan || paths.contains(where:accept), pending == nil else { return }
        let item=DispatchWorkItem { [weak self] in
            guard let self else { return };self.pending=nil
            DispatchQueue.main.async { [weak self] in self?.onChange() }
        }
        pending=item;queue.asyncAfter(deadline:.now()+delay,execute:item)
    }
    func stop() {
        pending?.cancel();pending=nil
        if let stream { FSEventStreamStop(stream);FSEventStreamInvalidate(stream);FSEventStreamRelease(stream);self.stream=nil }
    }
    deinit { stop() }
}

// Direct kernel write notifications keep the visible task rows current even when
// directory FSEvents are delayed. No timer runs while the files are idle.
final class TaskFileWatcher {
    private var sources:[String:DispatchSourceFileSystemObject]=[:]
    private var pending:DispatchWorkItem?
    func update(paths:[String],onChange:@escaping ()->Void) {
        let wanted=Set(paths)
        for path in Set(sources.keys).subtracting(wanted) { sources.removeValue(forKey:path)?.cancel() }
        for path in wanted where sources[path] == nil {
            let descriptor=open(path,O_EVTONLY)
            guard descriptor>=0 else{continue}
            let source=DispatchSource.makeFileSystemObjectSource(fileDescriptor:descriptor,eventMask:[.write,.extend,.rename,.delete,.revoke],queue:.main)
            source.setEventHandler { [weak self] in
                guard let self,self.pending == nil else{return}
                let work=DispatchWorkItem { [weak self] in self?.pending=nil;onChange() }
                self.pending=work;DispatchQueue.main.asyncAfter(deadline:.now()+0.8,execute:work)
            }
            source.setCancelHandler { close(descriptor) }
            sources[path]=source;source.resume()
        }
    }
    deinit {pending?.cancel();for source in sources.values {source.cancel()}}
}
