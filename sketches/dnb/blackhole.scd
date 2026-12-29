(
s.options.outDevice = "BlackHole 16ch";
s.options.numOutputBusChannels = 6;
s.options.numInputBusChannels = 0;
s.options.sampleRate = 48000;
~drumBus = nil; // allocated again for the new setup
s.reboot;
) 