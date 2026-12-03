part of '../customer_display.dart';

class _Welcome extends StatelessWidget {
  const _Welcome(this.data);
  final Json data;
  @override
  Widget build(BuildContext context) {
    final s = _style(context);
    return Container(
      decoration: s
          .card(color: s.c('promotion_start'))
          .copyWith(
            gradient: s.flag('promotion_gradient')
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [s.c('promotion_start'), s.c('promotion_end')],
                  )
                : null,
          ),
      child: LayoutBuilder(
        builder: (_, box) => Align(
          alignment: s.boxAlignment,
          child: SingleChildScrollView(
            padding: EdgeInsets.all(s.padding(box.biggest)),
            child: SizedBox(
              width: box.maxWidth,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: s.crossAlignment,
                children: [
                  if (s.flag('show_welcome_icon')) ...[
                    Container(
                      padding: EdgeInsets.all(s.gap(box.biggest)),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: s.c('promotion_text').withValues(alpha: .08),
                      ),
                      child: Icon(
                        switch (s.value('welcome_icon')) {
                          'restaurant' => Icons.restaurant_outlined,
                          'shopping_bag' => Icons.shopping_bag_outlined,
                          'heart' => Icons.favorite_border,
                          'star' => Icons.star_outline,
                          _ => Icons.local_cafe_outlined,
                        },
                        color: s.c('accent'),
                        size: s.n('welcome_icon_size'),
                      ),
                    ),
                    SizedBox(height: s.gap(box.biggest)),
                  ],
                  _DisplayHeading(
                    customerDisplayText(data, 'welcome'),
                    role: 'welcome_title_size',
                    color: s.c('promotion_text'),
                  ),
                  SizedBox(height: s.gap(box.biggest) * .6),
                  Text(
                    customerDisplayText(data, 'welcome_hint'),
                    textAlign: s.alignment,
                    style: s.text(
                      'welcome_subtitle_size',
                      color: s.c('promotion_text').withValues(alpha: .8),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Promotion extends StatefulWidget {
  const _Promotion({required this.data, required this.preview});
  final Json data;
  final bool preview;
  @override
  State<_Promotion> createState() => _PromotionState();
}

class _PromotionState extends State<_Promotion> {
  Timer? _timer;
  int index = 0;
  String _identity = '';
  List<Json> get items {
    final config = CustomerDisplaySettings.fromJson(widget.data['settings']);
    final type = config.promotionMode == 'video' ? 'video' : 'image';
    final all = jsonRows(widget.data['media'])
        .where((row) => row['type'] == type && row['path'] is String)
        .toList();
    return config.promotionMode == 'slideshow' ? all : all.take(1).toList();
  }

  @override
  void initState() {
    super.initState();
    _configure();
  }

  @override
  void didUpdateWidget(_Promotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    _configure();
  }

  void _configure() {
    final config = CustomerDisplaySettings.fromJson(widget.data['settings']);
    final key =
        '${items.map((item) => item['path']).join('|')}|${config.slideSeconds}';
    if (key == _identity) return;
    _identity = key;
    index = 0;
    _timer?.cancel();
    if (items.length > 1) {
      _timer = Timer.periodic(Duration(seconds: config.slideSeconds), (_) {
        if (mounted && items.isNotEmpty) {
          setState(() => index = (index + 1) % items.length);
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = items;
    final s = _style(context);
    if (entries.isEmpty) return _Welcome(widget.data);
    final item = entries[index % entries.length];
    final config = CustomerDisplaySettings.fromJson(widget.data['settings']);
    return ClipRRect(
      borderRadius: BorderRadius.circular(s.n('radius')),
      child: ColoredBox(
        color: s.c('promotion_start'),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedSwitcher(
              duration: Duration(
                milliseconds: s.n('slide_transition_ms').round(),
              ),
              child: SizedBox.expand(
                key: ValueKey(item['path']),
                child: item['type'] == 'video'
                    ? widget.preview
                          ? Center(
                              child: Text(
                                customerDisplayText(widget.data, 'video'),
                                style: s.text(
                                  'body_size',
                                  color: s.c('promotion_text'),
                                ),
                              ),
                            )
                          : _PromotionVideo(
                              path: item['path'] as String,
                              fit: s.value('video_fit') == 'cover'
                                  ? BoxFit.cover
                                  : BoxFit.contain,
                              fallback: _Welcome(widget.data),
                            )
                    : Image.file(
                        File(item['path'] as String),
                        fit: config.imageFit == 'contain'
                            ? BoxFit.contain
                            : BoxFit.cover,
                        errorBuilder: (_, _, _) => _Welcome(widget.data),
                      ),
              ),
            ),
            if (entries.length > 1 && s.flag('show_slide_dots'))
              Positioned(
                bottom: 20,
                left: 0,
                right: 0,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < entries.length; i++)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: i == index ? 24 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(
                            alpha: i == index ? 1 : .5,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PromotionVideo extends StatefulWidget {
  const _PromotionVideo({
    required this.path,
    required this.fallback,
    required this.fit,
  });
  final String path;
  final Widget fallback;
  final BoxFit fit;
  @override
  State<_PromotionVideo> createState() => _PromotionVideoState();
}

class _PromotionVideoState extends State<_PromotionVideo> {
  late final Player player;
  late final VideoController video;
  StreamSubscription<String>? errors;
  StreamSubscription<bool>? playing;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    player = Player();
    _videoPlayers[player.hashCode] = player;
    _videoStates[player.hashCode] = false;
    _videoError = null;
    playing = player.stream.playing.listen((value) {
      _videoStates[player.hashCode] = value;
    });
    video = VideoController(player);
    errors = player.stream.error.listen((error) {
      _videoError = error;
      if (mounted) setState(() => failed = true);
    });
    unawaited(_play());
  }

  Future<void> _play() async {
    try {
      await player.setVolume(0);
      await player.setPlaylistMode(PlaylistMode.loop);
      await player.open(Media(widget.path));
    } catch (error) {
      _videoError = error.toString();
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    unawaited(errors?.cancel());
    unawaited(playing?.cancel());
    _videoStates.remove(player.hashCode);
    unawaited(_releaseVideoPlayer(player));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => failed
      ? widget.fallback
      : Video(controller: video, controls: NoVideoControls, fit: widget.fit);
}
