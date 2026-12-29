import CoreGraphics
print(CGDisplayIsAsleep(CGMainDisplayID()) != 0 ? "asleep" : "awake")
