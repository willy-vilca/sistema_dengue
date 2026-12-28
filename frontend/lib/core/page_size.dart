/// A server page displays at most ten records. One extra record is requested
/// solely to determine whether a next page exists, and is never rendered.
const recordPageSize = 10;
const recordFetchSize = recordPageSize + 1;
