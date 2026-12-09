/// What the island asks of the sessions behind it.
enum IslandCommand {
    case openSession
    case closeSession
    case selectSession(Int)
    case split(Axis)
    case focusPane(Direction)
}
