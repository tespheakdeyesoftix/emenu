#ifndef RUNNER_CUSTOMER_DISPLAY_H_
#define RUNNER_CUSTOMER_DISPLAY_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_engine.h>
#include <windows.h>
#include <memory>

class CustomerDisplayHost {
 public:
  CustomerDisplayHost(flutter::FlutterEngine* engine, HWND cashier,
                      const flutter::DartProject& project);
  ~CustomerDisplayHost();
  void DisplaysChanged();
  void CashierMoved();

 private:
  struct State;
  std::unique_ptr<State> state_;
};
#endif
