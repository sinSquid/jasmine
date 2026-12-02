import 'package:flutter/material.dart';
import '../basic/commons.dart';
import 'init_screen.dart';

class CalculatorScreen extends StatelessWidget {
  const CalculatorScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      padding: const EdgeInsets.only(top: 10.0, left: 10.0),
      color: Theme.of(context).scaffoldBackgroundColor,
      child: const ContentBody(),
    ),
  );
}

class ContentBody extends StatefulWidget {
  const ContentBody({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => ContentBodyState();
}

class ContentBodyState extends State<ContentBody> {
  String sums = '0';
  String total = '0';
  String flag = '';
  int tag = 0;
  int? _highlightedOperator;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Color operatorBackground(int index) => _highlightedOperator == index
        ? colors.primaryContainer
        : colors.primary;
    Color operatorForeground(int index) => _highlightedOperator == index
        ? colors.onPrimaryContainer
        : colors.onPrimary;
    return Column(
      children: [
        SafeArea(child: Container()),
        Container(
          padding: const EdgeInsets.only(
            top: 10.0,
            left: 10.0,
            right: 20.0,
            bottom: 10.0,
          ),
          child: Container(
            alignment: Alignment.bottomRight,
            child: Text(
              sums,
              maxLines: 8,
              style: TextStyle(fontSize: 33, color: colors.onSurface),
            ),
          ),
        ),
        Expanded(child: Container()),
        Column(
          children: [
            Center(
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(32),
                        color: colors.surfaceContainerHighest,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          btnclick('重置');
                        },
                        child: Text(
                          'AC',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 20,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(
                            color: colors.surfaceContainerHighest,
                          ),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(32),
                        color: colors.surfaceContainerHighest,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          btnclick('加/减');
                        },
                        child: Text(
                          '+/-',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 20,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(
                            color: colors.surfaceContainerHighest,
                          ),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(32),
                        color: colors.surfaceContainerHighest,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          btnclick('百分号');
                        },
                        child: Text(
                          '%',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 25,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(
                            color: colors.surfaceContainerHighest,
                          ),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(24),
                        color: operatorBackground(0),
                        splashColor: operatorBackground(0),
                        onPressed: () {
                          btnclick('除');
                        },
                        child: Text(
                          '÷',
                          style: TextStyle(
                            color: operatorForeground(0),
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: operatorBackground(0)),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                ],
              ),
            ),
            Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(29),
                        color: colors.surfaceContainer,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          numClick('7');
                        },
                        child: Text(
                          '7',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: colors.surfaceContainer),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(29),
                        color: colors.surfaceContainer,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          numClick('8');
                        },
                        child: Text(
                          '8',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: colors.surfaceContainer),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(29),
                        color: colors.surfaceContainer,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          numClick('9');
                        },
                        child: Text(
                          '9',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: colors.surfaceContainer),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(24),
                        color: operatorBackground(1),
                        splashColor: operatorBackground(1),
                        onPressed: () {
                          btnclick('乘');
                        },
                        child: Text(
                          '×',
                          style: TextStyle(
                            color: operatorForeground(1),
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: operatorBackground(1)),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                ],
              ),
            ),
            Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(29),
                        color: colors.surfaceContainer,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          numClick('4');
                        },
                        child: Text(
                          '4',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: colors.surfaceContainer),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(29),
                        color: colors.surfaceContainer,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          numClick('5');
                        },
                        child: Text(
                          '5',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: colors.surfaceContainer),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(30),
                        color: colors.surfaceContainer,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          numClick('6');
                        },
                        child: Text(
                          '6',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: colors.surfaceContainer),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(24),
                        color: operatorBackground(2),
                        splashColor: operatorBackground(2),
                        onPressed: () {
                          btnclick('减');
                        },
                        child: Text(
                          '—',
                          style: TextStyle(
                            color: operatorForeground(2),
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: operatorBackground(2)),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                ],
              ),
            ),
            Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(29),
                        color: colors.surfaceContainer,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          numClick('1');
                        },
                        child: Text(
                          '1',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: colors.surfaceContainer),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(29),
                        color: colors.surfaceContainer,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          numClick('2');
                        },
                        child: Text(
                          '2',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: colors.surfaceContainer),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(29),
                        color: colors.surfaceContainer,
                        splashColor: colors.primaryContainer,
                        onPressed: () {
                          numClick('3');
                        },
                        child: Text(
                          '3',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: colors.surfaceContainer),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                  Expanded(
                    child: Container(
                      child: MaterialButton(
                        padding: EdgeInsets.all(24),
                        color: operatorBackground(3),
                        splashColor: operatorBackground(3),
                        onPressed: () {
                          btnclick('加');
                        },
                        child: Text(
                          '+',
                          style: TextStyle(
                            color: operatorForeground(3),
                            fontSize: 30,
                          ),
                        ),
                        shape: CircleBorder(
                          side: BorderSide(color: operatorBackground(3)),
                        ),
                      ),
                      alignment: Alignment.center,
                    ),
                    flex: 1,
                  ),
                ],
              ),
            ),
            Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Container(
                    child: MaterialButton(
                      padding: const EdgeInsets.only(
                        left: 70.0,
                        top: 20.0,
                        bottom: 20.0,
                        right: 76.0,
                      ),
                      color: colors.surfaceContainer,
                      splashColor: colors.primaryContainer,
                      onPressed: () {
                        numClick('0');
                      },
                      child: Text(
                        '0',
                        style: TextStyle(color: colors.onSurface, fontSize: 30),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(40),
                      ),
                    ),
                    margin: const EdgeInsets.only(left: 10.0),
                    alignment: Alignment.center,
                  ),
                  Container(
                    child: MaterialButton(
                      padding: EdgeInsets.all(29),
                      color: colors.surfaceContainer,
                      splashColor: colors.primaryContainer,
                      onPressed: () {
                        numClick('.');
                      },
                      child: Text(
                        '.',
                        style: TextStyle(color: colors.onSurface, fontSize: 30),
                      ),
                      shape: CircleBorder(
                        side: BorderSide(color: colors.surfaceContainer),
                      ),
                    ),
                    alignment: Alignment.center,
                  ),
                  Container(
                    child: MaterialButton(
                      padding: EdgeInsets.all(24),
                      color: colors.primary,
                      splashColor: colors.primaryContainer,
                      onPressed: () {
                        btnclick('等于');
                      },
                      child: Text(
                        '=',
                        style: TextStyle(color: colors.onPrimary, fontSize: 30),
                      ),
                      shape: CircleBorder(
                        side: BorderSide(color: colors.primary),
                      ),
                    ),
                    alignment: Alignment.center,
                  ),
                ],
              ),
            ),
          ],
        ),
        Expanded(child: Container()),
      ],
    );
  }

  bool _activating = false;

  void numClick(String digit) {
    setState(() {
      if (tag == 1 || sums == '错误') {
        sums = '0';
        tag = 0;
      }
      if (digit == '.') {
        if (!sums.contains('.') && !sums.contains('e')) sums += '.';
      } else if (sums == '0') {
        sums = digit;
      } else if (sums.length < 20) {
        sums += digit;
      }
    });
  }

  Future<void> _activate() async {
    if (_activating) return;
    _activating = true;
    try {
      await activateApp(context);
    } catch (_) {
      if (mounted) defaultToast(context, '进入失败，请重试');
    } finally {
      _activating = false;
    }
  }

  String _format(num value) {
    if (!value.isFinite) return '错误';
    final text = value.toString();
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  void _calculate() {
    if (flag.isEmpty) return;
    final left = num.tryParse(total), right = num.tryParse(sums);
    if (left == null || right == null) {
      sums = '错误';
    } else {
      switch (flag) {
        case '加':
          sums = _format(left + right);
          break;
        case '减':
          sums = _format(left - right);
          break;
        case '乘':
          sums = _format(left * right);
          break;
        case '除':
          sums = right == 0 ? '错误' : _format(left / right);
          break;
      }
    }
    flag = '';
  }

  void btnclick(String action) {
    if (sums == '55566686648') {
      _activate();
      return;
    }
    setState(() {
      _highlightedOperator = null;
      if (action == '重置') {
        sums = total = '0';
        flag = '';
        tag = 0;
        return;
      }
      if (action == '加/减' || action == '百分号') {
        final value = num.tryParse(sums);
        if (value == null) return;
        sums = _format(action == '加/减' ? -value : value / 100);
        tag = 0;
        return;
      }
      if (action == '等于') {
        _calculate();
        tag = 1;
        return;
      }
      final index = ['除', '乘', '减', '加'].indexOf(action);
      if (index < 0 || sums == '错误') return;
      if (flag.isNotEmpty && tag == 0) _calculate();
      if (sums == '错误') return;
      total = sums;
      flag = action;
      tag = 1;
      _highlightedOperator = index;
    });
  }
}
