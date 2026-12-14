// CoreMIDI handles and byte delivery. The host schedules note releases.
#+build darwin
package main

import "core:fmt"
import CF "core:sys/darwin/CoreFoundation"

foreign import midi "system:CoreMIDI.framework"
foreign import system_lib "system:System.framework"

// CoreMIDI object handles are UInt32 tokens, not pointers.
MIDIObjectRef :: distinct u32
MIDIClientRef :: MIDIObjectRef
MIDIPortRef :: MIDIObjectRef
MIDIEndpointRef :: MIDIObjectRef
MIDITimeStamp :: u64
ItemCount :: u64 // CoreMIDI's ItemCount is unsigned long (64-bit on macOS)
OSStatus :: i32

MIDINotifyProc :: #type proc "c" (message: rawptr, refCon: rawptr)

// CoreMIDI packs the packet list on four-byte boundaries. For one short
// packet, timeStamp, length and data start at offsets 4, 12 and 14. Natural
// alignment would shift the length field.
MIDIPacket :: struct #packed {
	timeStamp: MIDITimeStamp,
	length:    u16,
	data:      [256]u8,
}

MIDIPacketList :: struct #packed {
	numPackets: u32,
	packet:     MIDIPacket,
}

@(default_calling_convention = "c")
foreign midi {
	MIDIClientCreate :: proc(name: CF.StringRef, notifyProc: MIDINotifyProc, notifyRefCon: rawptr, outClient: ^MIDIClientRef) -> OSStatus ---
	MIDISourceCreate :: proc(client: MIDIClientRef, name: CF.StringRef, outSrc: ^MIDIEndpointRef) -> OSStatus ---
	MIDIOutputPortCreate :: proc(client: MIDIClientRef, name: CF.StringRef, outPort: ^MIDIPortRef) -> OSStatus ---
	MIDIGetNumberOfDestinations :: proc() -> ItemCount ---
	MIDIGetDestination :: proc(index: ItemCount) -> MIDIEndpointRef ---
	MIDIReceived :: proc(src: MIDIEndpointRef, pktlist: ^MIDIPacketList) -> OSStatus ---
	MIDISend :: proc(port: MIDIPortRef, dest: MIDIEndpointRef, pktlist: ^MIDIPacketList) -> OSStatus ---
	MIDIClientDispose :: proc(client: MIDIClientRef) -> OSStatus ---
}

// GarageBand and Logic need a current Mach host timestamp to play the
// packet reliably.
@(default_calling_convention = "c")
foreign system_lib {
	mach_absolute_time :: proc() -> u64 ---
}

Midi :: struct {
	client:   MIDIClientRef,
	source:   MIDIEndpointRef, // virtual source, always created
	port:     MIDIPortRef, // output port for the hardware destination
	dest:     MIDIEndpointRef, // first hardware destination, if any
	has_dest: bool,
	ok:       bool,
	debug:    bool, // --debug: log every MIDI message to stderr
	sent:     int, // running count of messages emitted (for --debug output)
}

@(private = "file")
cfstr :: proc(s: cstring) -> CF.StringRef {
	return CF.StringCreateWithCString(nil, s, CF.StringEncoding(CF.StringBuiltInEncodings.UTF8))
}

midi_init :: proc(debug := false) -> (m: Midi) {
	m.debug = debug
	name := cfstr("mallorca")
	defer CF.Release(name)
	if MIDIClientCreate(name, nil, nil, &m.client) != 0 {
		return // ok stays false; sends become no-ops
	}

	src_name := cfstr("mallorca out")
	defer CF.Release(src_name)
	MIDISourceCreate(m.client, src_name, &m.source)

	port_name := cfstr("mallorca port")
	defer CF.Release(port_name)
	MIDIOutputPortCreate(m.client, port_name, &m.port)

	if MIDIGetNumberOfDestinations() > 0 {
		m.dest = MIDIGetDestination(0)
		m.has_dest = m.dest != 0
	}
	m.ok = m.source != 0 || m.has_dest
	if m.debug {
		fmt.eprintfln(
			"midi: source=%d hardware_destinations=%d ok=%v",
			m.source,
			MIDIGetNumberOfDestinations(),
			m.ok,
		)
	}
	return
}

midi_shutdown :: proc(m: ^Midi) {
	if m.client != 0 {
		MIDIClientDispose(m.client)
	}
	m^ = {}
}

// Translate Mallorca's channel selector to CoreMIDI's zero-based channel.
// Selector 0 is omni; selectors 1-15 use matching user-facing MIDI channels.
midi_channel_targets :: proc(selector: u8) -> (targets: [16]u8, count: int) {
	if selector == 0 {
		for channel in u8(0) ..< 16 {
			targets[channel] = channel
		}
		return targets, len(targets)
	}
	targets[0] = (selector - 1) & 0x0f
	return targets, 1
}

// Send one short (status + two data bytes) MIDI message to the virtual source
// and, if present, the hardware destination. `status` contains no channel.
@(private = "file")
send_channel3 :: proc(m: ^Midi, status, selector, b1, b2: u8) {
	if !m.ok {
		return
	}
	targets, count := midi_channel_targets(selector)
	for channel in targets[:count] {
		b0 := (status & 0xf0) | channel
		pkts: MIDIPacketList
		pkts.numPackets = 1
		pkts.packet.timeStamp = mach_absolute_time() // "now" in host ticks
		pkts.packet.length = 3
		pkts.packet.data[0] = b0
		pkts.packet.data[1] = b1
		pkts.packet.data[2] = b2
		if m.source != 0 {
			MIDIReceived(m.source, &pkts)
		}
		if m.has_dest {
			MIDISend(m.port, m.dest, &pkts)
		}
		m.sent += 1
		if m.debug {
			fmt.eprintfln("midi tx #%d: %02x %02x %02x", m.sent, b0, b1, b2)
		}
	}
}

midi_note_on :: proc(m: ^Midi, channel, note, velocity: u8) {
	send_channel3(m, 0x90, channel, note & 0x7f, velocity & 0x7f)
}

midi_note_off :: proc(m: ^Midi, channel, note: u8) {
	send_channel3(m, 0x80, channel, note & 0x7f, 0)
}

midi_cc :: proc(m: ^Midi, channel, control, value: u8) {
	send_channel3(m, 0xb0, channel, control & 0x7f, value & 0x7f)
}

midi_pitch_bend :: proc(m: ^Midi, channel, lsb, msb: u8) {
	send_channel3(m, 0xe0, channel, lsb & 0x7f, msb & 0x7f)
}
