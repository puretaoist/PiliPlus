enum RcmdAppTrigger {
  initial(flush: 0, pull: true),
  refresh(flush: 6, pull: true),
  loadMore(flush: 8, pull: false);

  final int flush;
  final bool pull;

  const RcmdAppTrigger({
    required this.flush,
    required this.pull,
  });
}
