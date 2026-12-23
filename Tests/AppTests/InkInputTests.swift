import Testing

@testable import HTMLAIViewer

@Suite("What writes on a page")
struct InkInputTests {
  @Test(
    "The hint follows PencilKit's default policy",
    arguments: [
      // iPhone, or iPad where a finger may draw.
      (true, false, InkInput.finger),
      // iPad with "Only Draw with Apple Pencil".
      (true, true, .pencil),
      // Without the tool picker only Apple Pencil draws, whatever the setting says.
      (false, false, .pencil),
      (false, true, .pencil),
    ])
  func defaultPolicy(isToolPickerVisible: Bool, pencilOnly: Bool, expected: InkInput) {
    #expect(
      InkInput.current(
        anyInput: false, isToolPickerVisible: isToolPickerVisible, pencilOnly: pencilOnly)
        == expected)
  }

  @Test("With any input allowed a finger always writes")
  func anyInput() {
    #expect(
      InkInput.current(anyInput: true, isToolPickerVisible: false, pencilOnly: true) == .finger)
  }
}
