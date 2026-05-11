pub fn init(T: type) type {
    return struct {
        s: []T,
        width: u32, 
        height: u32, 
        const Self = @This();

        pub fn validIndex(self: *Self, i: usize) bool {
            return i < self.height;
        }

        pub fn fromArray(array: []T, width: u32, height: u32) !Self {
            if (width*height != array.len) {
                return ListError.Overflow;
            }
            return Self {
                .s = array,
                .width = width,
                .height = height,
            };
        }

        pub fn index(self: *Self, i: usize) []T {
            const startIndex = self.width * i;
            const endIndex = startIndex + self.width - 1; 
            const row = self.s[startIndex..endIndex+1];
            return row;
        }
    };
}

const ListError = error {
    Overflow
};
