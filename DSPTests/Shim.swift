import Foundation
// Minimal stand-ins for AudioToolbox / os so the real renderer source can run on Linux.
struct AudioBuffer { var mNumberChannels: UInt32; var mDataByteSize: UInt32; var mData: UnsafeMutableRawPointer? }
struct AudioBufferList { var mNumberBuffers: UInt32; var storage: UnsafeMutablePointer<AudioBuffer> }
struct UnsafeMutableAudioBufferListPointer {
    let p: UnsafeMutablePointer<AudioBufferList>
    init(_ p: UnsafeMutablePointer<AudioBufferList>) { self.p = p }
    var count: Int { Int(p.pointee.mNumberBuffers) }
    subscript(i: Int) -> AudioBuffer { p.pointee.storage[i] }
}
struct os_unfair_lock_s { var mutex = pthread_mutex_t() }
func os_unfair_lock_lock(_ p: UnsafeMutablePointer<os_unfair_lock_s>) { pthread_mutex_lock(&p.pointee.mutex) }
func os_unfair_lock_unlock(_ p: UnsafeMutablePointer<os_unfair_lock_s>) { pthread_mutex_unlock(&p.pointee.mutex) }
func os_unfair_lock_trylock(_ p: UnsafeMutablePointer<os_unfair_lock_s>) -> Bool { pthread_mutex_trylock(&p.pointee.mutex) == 0 }
