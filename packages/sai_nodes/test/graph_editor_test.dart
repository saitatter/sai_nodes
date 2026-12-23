import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sai_nodes/sai_nodes.dart';

GraphController fixture({bool far = false}) {
  final registry = NodeDefinitionRegistry();
  registry.register(
    DeclarativeNodeDefinition(
      type: 'number',
      displayName: 'Number',
      ports: [
        StaticPortFamily([
          ResolvedPort(
            id: 'value.in',
            direction: GraphPortDirection.input,
            kind: GraphPortKind.data,
            dataType: 'core.number',
            label: 'Value',
            maxConnections: 1,
          ),
          ResolvedPort(
            id: 'value.out',
            direction: GraphPortDirection.output,
            kind: GraphPortKind.data,
            dataType: 'core.number',
            label: 'Value',
          ),
        ]),
      ],
      fields: [
        StaticFieldFamily([
          ResolvedField(
            id: 'value',
            label: 'Value',
            kind: GraphFieldKind.number,
          ),
        ]),
      ],
    ),
  );
  return GraphController(
    document: GraphDocument(
      id: 'd',
      spaces: {
        'main': GraphSpace(
          id: 'main',
          nodes: {
            'a': GraphNode(id: 'a', type: 'number', data: {'value': 1}),
            'b': GraphNode(id: 'b', type: 'number', data: {'value': 2}),
          },
          nodePresentations: {
            'a': NodePresentation(
              nodeId: 'a',
              position: const GraphPoint(50, 60),
            ),
            'b': NodePresentation(
              nodeId: 'b',
              position: GraphPoint(far ? 20000 : 450, 60),
            ),
          },
        ),
      },
    ),
    resolver: GraphResolver(
      definitions: registry,
      types: GraphTypeSystem.core(),
    ),
  );
}

Future<void> mount(
  WidgetTester tester,
  GraphController graph, {
  GraphExecutionVisualSource? source,
  GraphNodeWidgetBuilder? builder,
  Future<GraphNode?> Function(GraphNodePickerRequest)? picker,
  bool minimap = false,
}) async {
  if (!tester.testTextInput.isRegistered) {
    tester.testTextInput.register();
    addTearDown(tester.testTextInput.unregister);
  }
  await tester.binding.setSurfaceSize(const Size(900, 650));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: NodeEditor(
          controller: graph,
          showMinimap: minimap,
          executionSource: source,
          nodeBuilder: builder,
          onCreateNode: picker,
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets(
    'pending clipboard reads cannot paste into a switched controller',
    (tester) async {
      final first = fixture(), second = fixture();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      first.select(GraphSelection(nodes: {'a'}));
      final encoded = GraphFragment.capture(first).encode();
      final read = Completer<void>();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.getData') {
            await read.future;
            return {'text': encoded};
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      Widget canvas(GraphController graph) => MaterialApp(
        home: Scaffold(
          body: NodeEditor(key: const ValueKey('canvas'), controller: graph),
        ),
      );
      await tester.pumpWidget(canvas(first));
      await tester.tapAt(const Offset(600, 400));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpWidget(canvas(second));
      final count = second.activeSpace!.nodes.length;
      read.complete();
      await tester.pump();
      expect(second.activeSpace!.nodes.length, count);
      expect(second.canUndo, false);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'duplicate shortcut delegates host dependency capture and paste',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      var captured = 0, pasted = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NodeEditor(
              controller: graph,
              captureFragment: () {
                captured++;
                return GraphFragment.capture(
                  graph,
                  hostPayload: {'dependency': 'fixture'},
                );
              },
              pasteFragment: (fragment) {
                pasted++;
                expect(fragment.hostPayload['dependency'], 'fixture');
                graph.pasteGraphFragment(fragment);
              },
            ),
          ),
        ),
      );
      await tester.tapAt(const Offset(600, 400));
      graph.select(GraphSelection(nodes: {'a'}));
      final count = graph.activeSpace!.nodes.length;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(captured, 1);
      expect(pasted, 1);
      expect(graph.activeSpace!.nodes.length, count + 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'host headers and typed port labels reuse default geometry and cached bodies',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      var headers = 0, labels = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: NodeEditor(
            controller: graph,
            headerBuilder: (context, node) {
              headers++;
              return Text('Header ${node.node.id}');
            },
            portLabelBuilder: (context, node, port) {
              labels++;
              return Text('${port.direction.name} ${port.dataType}');
            },
          ),
        ),
      );
      expect(find.text('Header a'), findsOneWidget);
      final before = (headers, labels);
      final scene = GraphSceneBuilder().build(graph);
      final anchor = scene.nodes['a']!.geometry.ports['value.out']!;
      expect(
        tester.getCenter(find.byKey(const ValueKey('port:a:value.out'))).dx,
        closeTo(anchor.x, 1),
      );
      graph.setCamera(const GraphCamera(offset: GraphPoint(20, 30)));
      await tester.pump();
      expect((headers, labels), before);
      expect(
        tester.getCenter(find.byKey(const ValueKey('port:a:value.out'))).dx,
        closeTo(anchor.x + 20, 1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'edge auto-scroll keeps a node drag active and coalesces its history',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      await mount(tester, graph);
      final drag = await tester.startGesture(const Offset(80, 75));
      await drag.moveTo(const Offset(885, 80));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 200));
      expect(graph.camera.offset.x, lessThan(0));
      expect(graph.undoCount, 1);
      await drag.up();
      await tester.pumpAndSettle();
      graph.undo();
      expect(
        graph.activeSpace!.nodePresentations['a']!.position,
        const GraphPoint(50, 60),
      );
    },
  );
  testWidgets(
    'node resizing and frame/comment dragging use transactional geometry',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      await mount(tester, graph);
      final node = tester.getRect(find.byKey(const ValueKey('node:a')));
      await tester.dragFrom(
        node.bottomRight - const Offset(4, 4),
        const Offset(40, 30),
      );
      await tester.pumpAndSettle();
      expect(graph.activeSpace!.nodePresentations['a']!.size!.width, 300);
      graph.selectAll();
      final scene = GraphSceneBuilder().build(graph);
      final bounds = scene.nodes.values
          .map((node) => node.geometry.bounds)
          .reduce((a, b) => a.union(b))
          .inflate(24);
      graph.createFrameFromSelection(bounds, idFactory: () => 'frame');
      await tester.pump();
      await tester.dragFrom(
        Offset(bounds.left + 10, bounds.top + 10),
        const Offset(20, 30),
      );
      await tester.pumpAndSettle();
      expect(
        graph.activeSpace!.nodePresentations['a']!.position,
        const GraphPoint(70, 90),
      );
      graph.execute(
        CreateCommentCommand(
          'main',
          GraphComment(
            id: 'note',
            bounds: const GraphRect(500, 350, 200, 100),
            text: 'Note',
          ),
        ),
      );
      await tester.pump();
      await tester.dragFrom(const Offset(520, 365), const Offset(30, 40));
      await tester.pumpAndSettle();
      expect(
        graph.activeSpace!.comments['note']!.bounds,
        const GraphRect(530, 390, 200, 100),
      );
      graph.undo();
      expect(
        graph.activeSpace!.comments['note']!.bounds,
        const GraphRect(500, 350, 200, 100),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'reconnect preserves connection identity and waypoint dragging is undoable',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      await mount(tester, graph);
      graph.execute(
        AddConnectionCommand(
          'main',
          GraphConnection(
            id: 'stable',
            from: const PortRef(nodeId: 'a', portId: 'value.out'),
            to: const PortRef(nodeId: 'b', portId: 'value.in'),
            kind: GraphConnectionKind.data,
          ),
        ),
      );
      await tester.pump();
      final from = tester.getCenter(
            find.byKey(const ValueKey('port:b:value.in')),
          ),
          to = tester.getCenter(find.byKey(const ValueKey('port:a:value.in')));
      await tester.dragFrom(from, to - from);
      await tester.pumpAndSettle();
      expect(graph.activeSpace!.connections.keys, ['stable']);
      expect(graph.activeSpace!.connections['stable']!.to.nodeId, 'a');
      graph.undo();
      graph.execute(
        UpdateConnectionPresentationCommand(
          'main',
          ConnectionPresentation(
            connectionId: 'stable',
            waypoints: [const GraphPoint(380, 220)],
          ),
        ),
      );
      graph.select(GraphSelection(connections: {'stable'}));
      await tester.pump();
      await tester.dragFrom(const Offset(380, 220), const Offset(20, 40));
      await tester.pumpAndSettle();
      expect(graph.activeSpace!.connectionPresentations['stable']!.waypoints, [
        const GraphPoint(400, 260),
      ]);
      graph.undo();
      expect(graph.activeSpace!.connectionPresentations['stable']!.waypoints, [
        const GraphPoint(380, 220),
      ]);
    },
  );
  testWidgets(
    'create connection by dragging ports, move node and undo deletion',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      await mount(tester, graph);
      final source = tester.getCenter(
            find.byKey(const ValueKey('port:a:value.out')),
          ),
          target = tester.getCenter(
            find.byKey(const ValueKey('port:b:value.in')),
          );
      await tester.dragFrom(source, target - source);
      await tester.pumpAndSettle();
      expect(graph.activeSpace!.connections.length, 1);
      expect(graph.resolution.diagnostics, isEmpty);
      final header =
          tester.getTopLeft(find.byKey(const ValueKey('node:a'))) +
          const Offset(30, 15);
      await tester.dragFrom(header, const Offset(45, 55));
      await tester.pumpAndSettle();
      expect(
        graph.activeSpace!.nodePresentations['a']!.position,
        const GraphPoint(95, 115),
      );
      final before = graph.document;
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(graph.activeSpace!.nodes.keys, ['b']);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(graph.document, before);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'typed fields retain focus and graph shortcuts do not delete text-editing nodes',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      await mount(tester, graph);
      final field = find.descendant(
        of: find.byKey(const ValueKey('node:a')),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, '42');
      await tester.pump();
      expect(graph.activeSpace!.nodes['a']!.data['value'], 42);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(graph.activeSpace!.nodes.length, 2);
      expect(FocusManager.instance.primaryFocus?.hasFocus, true);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'viewport virtualization keeps focused field alive when panning away',
    (tester) async {
      final graph = fixture(far: true);
      addTearDown(graph.dispose);
      await mount(tester, graph);
      expect(find.byKey(const ValueKey('node:a')), findsOneWidget);
      expect(find.byKey(const ValueKey('node:b')), findsNothing);
      await tester.tap(find.byType(TextField));
      await tester.pump();
      graph.setCamera(const GraphCamera(offset: GraphPoint(-20000, 0)));
      await tester.pump();
      expect(find.byKey(const ValueKey('node:a')), findsOneWidget);
      expect(find.byKey(const ValueKey('node:b')), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.hasFocus, true);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      graph.setCamera(const GraphCamera(offset: GraphPoint(-20001, 0)));
      await tester.pump();
      expect(find.byKey(const ValueKey('node:a')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'execution snapshots repaint without rebuilding node contents or dirtying graph',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      final visuals = GraphExecutionVisualController();
      addTearDown(visuals.dispose);
      var builds = 0;
      await mount(
        tester,
        graph,
        source: visuals,
        builder: (context, node) {
          builds++;
          return ColoredBox(color: Colors.grey, child: Text(node.label));
        },
      );
      final baseline = builds;
      visuals.apply(
        GraphExecutionSnapshot(
          executionId: 'run',
          nodes: {
            const ScopedNodeRef('main', 'a'): NodeExecutionVisual(
              status: GraphExecutionStatus.running,
              activeCount: 2,
              invocationCount: 3,
            ),
          },
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(builds, baseline);
      expect(graph.isDirty, false);
      visuals.apply(
        GraphExecutionSnapshot(
          nodes: {
            const ScopedNodeRef('main', 'a'): NodeExecutionVisual(
              status: GraphExecutionStatus.completed,
              invocationCount: 3,
              duration: const Duration(milliseconds: 25),
            ),
          },
        ),
      );
      await tester.pump();
      expect(builds, baseline);
      expect(graph.document.toJson().containsKey('execution'), false);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'drop-to-create connects a compatible node in one history entry',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      await mount(
        tester,
        graph,
        picker: (request) async =>
            GraphNode(id: 'created', type: 'number', data: {'value': 3}),
      );
      final start = tester.getCenter(
        find.byKey(const ValueKey('port:a:value.out')),
      );
      await tester.dragFrom(start, const Offset(80, 200));
      await tester.pumpAndSettle();
      expect(graph.activeSpace!.nodes.length, 3);
      expect(graph.activeSpace!.connections.length, 1);
      expect(graph.undoCount, 1);
      graph.undo();
      await tester.pump();
      expect(graph.activeSpace!.nodes.length, 2);
      expect(graph.activeSpace!.connections, isEmpty);
    },
  );
  Offset port(WidgetTester tester, String id) =>
      tester.getCenter(find.byKey(ValueKey('port:$id')));
  testWidgets('a dragged connection snaps to a nearby compatible port', (
    tester,
  ) async {
    final graph = fixture();
    addTearDown(graph.dispose);
    await mount(tester, graph);
    final start = port(tester, 'a:value.out');
    final target = port(tester, 'b:value.in');
    await tester.dragFrom(start, target + const Offset(-20, 18) - start);
    await tester.pumpAndSettle();
    final edge = graph.activeSpace!.connections.values.single;
    expect(edge.from, const PortRef(nodeId: 'a', portId: 'value.out'));
    expect(edge.to, const PortRef(nodeId: 'b', portId: 'value.in'));
    graph.undo();
    await tester.pump();
    await tester.dragFrom(start, target + const Offset(-60, 60) - start);
    await tester.pumpAndSettle();
    expect(graph.activeSpace!.connections, isEmpty);
    expect(tester.takeException(), isNull);
  });
  testWidgets('snapping prefers an identical type over an accepting one', (
    tester,
  ) async {
    ResolvedPort data(String id, GraphPortDirection direction, String type) =>
        ResolvedPort(
          id: id,
          direction: direction,
          kind: GraphPortKind.data,
          dataType: type,
          label: id,
        );
    final registry = NodeDefinitionRegistry()
      ..register(
        DeclarativeNodeDefinition(
          type: 'source',
          displayName: 'Source',
          ports: [
            StaticPortFamily([
              data('out', GraphPortDirection.output, 'core.number'),
            ]),
          ],
        ),
      )
      ..register(
        DeclarativeNodeDefinition(
          type: 'sink',
          displayName: 'Sink',
          ports: [
            StaticPortFamily([
              data('text', GraphPortDirection.input, 'core.string'),
              data('any', GraphPortDirection.input, 'core.any'),
              data('number', GraphPortDirection.input, 'core.number'),
            ]),
          ],
        ),
      );
    final graph = GraphController(
      document: GraphDocument(
        id: 'd',
        spaces: {
          'main': GraphSpace(
            id: 'main',
            nodes: {
              'a': GraphNode(id: 'a', type: 'source'),
              'b': GraphNode(id: 'b', type: 'sink'),
            },
            nodePresentations: {
              'a': NodePresentation(
                nodeId: 'a',
                position: const GraphPoint(50, 60),
              ),
              'b': NodePresentation(
                nodeId: 'b',
                position: const GraphPoint(450, 60),
              ),
            },
          ),
        },
      ),
      resolver: GraphResolver(
        definitions: registry,
        types: GraphTypeSystem.core(),
      ),
    );
    addTearDown(graph.dispose);
    await mount(tester, graph);
    final start = port(tester, 'a:out');
    Future<String> drop(Offset at) async {
      await tester.dragFrom(start, at - start);
      await tester.pumpAndSettle();
      final id = graph.activeSpace!.connections.values.last.to.portId;
      graph.undo();
      await tester.pump();
      return id;
    }

    final any = port(tester, 'b:any'), number = port(tester, 'b:number');
    expect(await drop(Offset(any.dx, (any.dy + number.dy) / 2 - 2)), 'number');
    expect(await drop(any), 'any');
    // The nearest port has another type, so the closest compatible one wins.
    expect(await drop(port(tester, 'b:text') + const Offset(0, 8)), 'any');
  });
  testWidgets('a new connection replaces the one a single port holds', (
    tester,
  ) async {
    final graph = fixture();
    addTearDown(graph.dispose);
    graph.execute(
      AddNodeCommand(
        'main',
        GraphNode(id: 'c', type: 'number', data: {'value': 3}),
        presentation: NodePresentation(
          nodeId: 'c',
          position: const GraphPoint(50, 300),
        ),
      ),
    );
    await mount(tester, graph);
    final target = port(tester, 'b:value.in');
    for (final source in ['a', 'c']) {
      final start = port(tester, '$source:value.out');
      await tester.dragFrom(start, target - start);
      await tester.pumpAndSettle();
    }
    expect(graph.activeSpace!.connections.values.single.from.nodeId, 'c');
    graph.undo();
    expect(graph.activeSpace!.connections.values.single.from.nodeId, 'a');
    expect(tester.takeException(), isNull);
  });
  testWidgets('moving a frame carries nested frames and comments', (
    tester,
  ) async {
    final graph = fixture();
    addTearDown(graph.dispose);
    graph.transaction((tx) {
      for (final (id, bounds) in const [
        ('inner', GraphRect(40, 45, 280, 190)),
        ('outer', GraphRect(10, 5, 380, 300)),
      ]) {
        tx.execute(
          CreateFrameCommand(
            'main',
            GraphFrame(
              id: id,
              title: id,
              bounds: bounds,
              metadata: {'membership': 'contains'},
            ),
          ),
        );
      }
      tx.execute(
        CreateCommentCommand(
          'main',
          GraphComment(
            id: 'note',
            bounds: const GraphRect(40, 250, 100, 40),
            text: 'n',
          ),
        ),
      );
    }, label: 'Seed');
    await mount(tester, graph);
    // The inner frame stays reachable although the outer one was added later.
    await tester.tapAt(const Offset(300, 50));
    await tester.pump();
    expect(graph.selection.frames, {'inner'});
    await tester.dragFrom(const Offset(300, 12), const Offset(0, 60));
    await tester.pumpAndSettle();
    final space = graph.activeSpace!;
    expect(space.frames['outer']!.bounds.top, 65);
    expect(space.frames['inner']!.bounds.top, 105);
    expect(space.frames['inner']!.memberNodeIds, {'a'});
    expect(space.comments['note']!.bounds.top, 310);
    expect(space.nodePresentations['a']!.position, const GraphPoint(50, 120));
  });
  testWidgets('hosts can edit the context menu', (tester) async {
    final graph = fixture();
    addTearDown(graph.dispose);
    GraphMenuTarget? target;
    var custom = 0;
    await tester.binding.setSurfaceSize(const Size(900, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NodeEditor(
            controller: graph,
            contextMenuActions: (value, actions) {
              target = value;
              return [
                for (final action in actions)
                  if (action.id == 'frame')
                    action.copyWith(
                      label: 'Group nodes',
                      onSelected: () => custom++,
                    )
                  else if (action.id != 'comment')
                    action,
              ];
            },
          ),
        ),
      ),
    );
    await tester.pump();
    final node = tester.getCenter(find.byKey(const ValueKey('node:a')));
    await tester.tapAt(node, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(target?.nodeId, 'a');
    expect(find.text('Add comment'), findsNothing);
    await tester.tap(find.text('Group nodes'));
    await tester.pumpAndSettle();
    expect(custom, 1);
    expect(graph.activeSpace!.frames, isEmpty);
    await tester.tapAt(node, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete selection'));
    await tester.pumpAndSettle();
    expect(graph.activeSpace!.nodes.keys, ['b']);
  });
  testWidgets(
    'frames rename by double click and do not collect nodes on the way',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      graph.execute(
        CreateFrameCommand(
          'main',
          GraphFrame(
            id: 'f',
            title: 'Old',
            bounds: const GraphRect(20, 10, 320, 240),
            metadata: {'membership': 'contains'},
          ),
        ),
      );
      await mount(tester, graph);
      expect(graph.activeSpace!.frames['f']!.memberNodeIds, {'a'});
      final gesture = await tester.startGesture(const Offset(200, 20));
      await gesture.moveBy(const Offset(400, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 300));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        graph.activeSpace!.nodePresentations['b']!.position,
        const GraphPoint(450, 60),
      );
      expect(
        graph.activeSpace!.nodePresentations['a']!.position,
        const GraphPoint(450, 360),
      );
      graph.undo();
      await tester.pump();
      await tester.tapAt(const Offset(200, 20));
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Alerts');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(graph.activeSpace!.frames['f']!.title, 'Alerts');
    },
  );
  testWidgets(
    'marquee selects nodes and minimap interaction stays outside canvas gestures',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      await mount(tester, graph, minimap: true);
      await tester.dragFrom(const Offset(20, 20), const Offset(730, 220));
      await tester.pumpAndSettle();
      expect(graph.selection.nodes, {'a', 'b'});
      final revision = graph.revision;
      await tester.tap(find.text('Hide minimap'));
      await tester.pumpAndSettle();
      expect(graph.selection.nodes, {'a', 'b'});
      expect(graph.revision, revision);
      expect(find.text('Show minimap'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'context comment editing and connection waypoint undo are functional',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      await mount(tester, graph);
      graph.execute(
        AddConnectionCommand(
          'main',
          GraphConnection(
            id: 'e',
            from: const PortRef(nodeId: 'a', portId: 'value.out'),
            to: const PortRef(nodeId: 'b', portId: 'value.in'),
            kind: GraphConnectionKind.data,
          ),
        ),
      );
      await tester.pump();
      const midpoint = Offset(380, 112);
      await tester.tapAt(midpoint);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(midpoint);
      await tester.pumpAndSettle();
      expect(
        graph.activeSpace!.connectionPresentations['e']!.waypoints.length,
        1,
      );
      graph.undo();
      await tester.pump();
      expect(graph.activeSpace!.connectionPresentations, isEmpty);
      await tester.tapAt(
        const Offset(450, 350),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add comment'));
      await tester.pumpAndSettle();
      expect(graph.activeSpace!.comments.length, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'wheel zoom preserves pointer anchor and touch pinch remains ephemeral',
    (tester) async {
      final graph = fixture();
      addTearDown(graph.dispose);
      await mount(tester, graph);
      const anchor = GraphPoint(350, 250);
      final world = graph.camera.viewportToWorld(anchor);
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(350, 250),
          scrollDelta: Offset(0, -100),
        ),
      );
      await tester.pump();
      expect(
        graph.camera.viewportToWorld(anchor).distanceTo(world),
        lessThan(.00001),
      );
      expect(graph.isDirty, false);
      final first = await tester.startGesture(
        const Offset(300, 300),
        pointer: 1,
      );
      final second = await tester.startGesture(
        const Offset(500, 300),
        pointer: 2,
      );
      final before = graph.camera.zoom;
      await second.moveTo(const Offset(600, 300));
      await tester.pump();
      expect(graph.camera.zoom, greaterThan(before));
      await first.up();
      await second.up();
      expect(graph.isDirty, false);
      expect(tester.takeException(), isNull);
    },
  );
}
