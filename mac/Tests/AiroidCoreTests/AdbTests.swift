import Testing
@testable import AiroidCore

@Test func picksThePairedPhone() {
    let listing = """
    List of devices attached
    emulator-5554   device product:sdk model:Pixel_8 transport_id:1
    ORB123          device usb:1-1 model:RMX3868 transport_id:2
    OLD999          unauthorized usb:1-2
    """
    #expect(adbSerial(in: listing, model: "RMX3868") == "ORB123")
    #expect(adbSerial(in: listing, model: "Pixel 8") == "emulator-5554")
    #expect(adbSerial(in: listing, model: "Other") == nil)
    #expect(adbSerial(in: listing + "\nS1 device model:SM_G991B\n", model: "SM-G991B") == "S1")
    #expect(adbSerial(in: "List of devices attached\nA1  device model:X", model: "Other") == "A1")
}
